import CoreAudio
import Foundation

/// Why a tap could not be created.
public enum TapError: Error, CustomStringConvertible {
    case noProcesses
    case noOutputDevice
    case permissionDenied
    case createTapFailed(OSStatus)
    case createAggregateFailed(OSStatus)
    case createIOProcFailed(OSStatus)
    case startFailed(OSStatus)

    public var description: String {
        switch self {
        case .noProcesses: return "no audio process to tap"
        case .noOutputDevice: return "no default output device"
        case .permissionDenied:
            return "audio permission missing: allow Volume Split in System Settings > Privacy & Security > Screen & System Audio Recording"
        case .createTapFailed(let status):
            return "could not create the tap (status \(status)); is the audio permission granted?"
        case .createAggregateFailed(let status): return "could not create the aggregate device (status \(status))"
        case .createIOProcFailed(let status): return "could not create the audio callback (status \(status))"
        case .startFailed(let status): return "could not start the audio callback (status \(status))"
        }
    }
}

/// Levels measured by a running tap, since it started.
public struct TapStats: Sendable {
    public var callbacks: Int
    /// Number of audio buffers that could not be copied because input and output differ.
    public var mismatches: Int
    public var inputSquareSum: Double
    public var outputSquareSum: Double
    public var samples: Int

    public static let zero = TapStats(callbacks: 0, mismatches: 0, inputSquareSum: 0, outputSquareSum: 0, samples: 0)

    public var inputRMS: Double { samples > 0 ? (inputSquareSum / Double(samples)).squareRoot() : 0 }
    public var outputRMS: Double { samples > 0 ? (outputSquareSum / Double(samples)).squareRoot() : 0 }
}

/// Captures the sound of some processes, mutes it at its source and plays it back
/// through the current output device with a different volume.
///
/// The chain is: process tap -> private aggregate device (output device + tap) -> audio callback.
/// The original sound is muted only while the tap is read (`mutedWhenTapped`),
/// so it comes back by itself if this app stops or crashes.
public final class TapSession {
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private(set) public var isRunning = false

    // Shared with the audio thread: plain memory, no locks and no allocation while playing.
    // Target gain, written by the main thread.
    private let gainPointer = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    // Gain actually applied: it glides towards the target so that a change makes no click.
    private let currentGainPointer = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    // callbacks, mismatches, input square sum, output square sum, samples
    private let meters = UnsafeMutablePointer<Double>.allocate(capacity: 5)

    public init(objectIDs: [UInt32], gain: Float) throws {
        gainPointer.pointee = gain
        currentGainPointer.pointee = gain
        meters.initialize(repeating: 0, count: 5)

        do {
            try build(objectIDs: objectIDs)
        } catch {
            // deinit runs after this throw and frees the shared memory.
            teardown()
            throw error
        }
    }

    deinit {
        stop()
        gainPointer.deallocate()
        currentGainPointer.deallocate()
        meters.deallocate()
    }

    /// Volume factor applied to the captured sound: 1.0 is unchanged, 0.5 is half the amplitude.
    /// The change is applied gradually (about 15 ms) to avoid clicks.
    public func setGain(_ gain: Float) {
        gainPointer.pointee = gain
    }

    public func stats() -> TapStats {
        TapStats(
            callbacks: Int(meters[0]),
            mismatches: Int(meters[1]),
            inputSquareSum: meters[2],
            outputSquareSum: meters[3],
            samples: Int(meters[4])
        )
    }

    public func start() throws {
        guard !isRunning, let ioProcID else { return }
        let status = AudioDeviceStart(aggregateID, ioProcID)
        guard status == noErr else { throw TapError.startFailed(status) }
        isRunning = true
    }

    /// Stops playback and releases every Core Audio object. The original sound comes back.
    public func stop() {
        teardown()
        isRunning = false
    }

    // MARK: - Setup

    private func build(objectIDs: [UInt32]) throws {
        guard !objectIDs.isEmpty else { throw TapError.noProcesses }
        guard let outputUID = HAL.defaultOutputDeviceUID() else { throw TapError.noOutputDevice }

        let description = CATapDescription(stereoMixdownOfProcesses: objectIDs.map { AudioObjectID($0) })
        description.uuid = UUID()
        description.name = "Volume Split"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw TapError.createTapFailed(status) }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Volume Split \(description.uuid.uuidString.prefix(8))",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { throw TapError.createAggregateFailed(status) }

        let gain = gainPointer
        let current = currentGainPointer
        let meters = meters
        // A nil queue runs the callback on the system's real-time audio thread, which keeps
        // playing smoothly even when the Mac is busy (a compile, a big download).
        status = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, nil) {
            _, inputData, _, outputData, _ in
            TapSession.process(
                inputData: inputData, outputData: outputData,
                gain: gain, currentGain: current, meters: meters
            )
        }
        guard status == noErr else { throw TapError.createIOProcFailed(status) }
    }

    private func teardown() {
        if let procID = ioProcID, aggregateID != AudioObjectID(kAudioObjectUnknown) {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        ioProcID = nil
        if aggregateID != AudioObjectID(kAudioObjectUnknown) {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != AudioObjectID(kAudioObjectUnknown) {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    // MARK: - Audio thread

    /// Share of the remaining gain difference applied at each sample (about 15 ms to settle).
    private static let glideCoefficient: Float = 0.0008

    /// Copies the captured sound to the output, multiplied by the gain.
    /// Runs on a real-time thread: no allocation, no lock, no logging.
    private static func process(
        inputData: UnsafePointer<AudioBufferList>,
        outputData: UnsafeMutablePointer<AudioBufferList>,
        gain: UnsafeMutablePointer<Float>,
        currentGain: UnsafeMutablePointer<Float>,
        meters: UnsafeMutablePointer<Double>
    ) {
        let input = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        let output = UnsafeMutableAudioBufferListPointer(outputData)
        let target = gain.pointee
        var factor = currentGain.pointee

        var inputSquares = 0.0
        var outputSquares = 0.0
        var samples = 0

        for index in 0..<output.count {
            let outBuffer = output[index]
            guard let outMemory = outBuffer.mData else { continue }

            guard index < input.count,
                  let inMemory = input[index].mData,
                  input[index].mDataByteSize == outBuffer.mDataByteSize else {
                memset(outMemory, 0, Int(outBuffer.mDataByteSize))
                meters[1] += 1
                continue
            }

            let count = Int(outBuffer.mDataByteSize) / MemoryLayout<Float>.size
            let source = inMemory.assumingMemoryBound(to: Float.self)
            let destination = outMemory.assumingMemoryBound(to: Float.self)
            for sample in 0..<count {
                // One-pole glide of the gain towards its target: no click on a volume change.
                factor += (target - factor) * glideCoefficient
                let value = source[sample]
                let scaled = value * factor
                destination[sample] = scaled
                inputSquares += Double(value * value)
                outputSquares += Double(scaled * scaled)
            }
            samples += count
        }

        currentGain.pointee = factor
        meters[0] += 1
        meters[2] += inputSquares
        meters[3] += outputSquares
        meters[4] += Double(samples)
    }
}
