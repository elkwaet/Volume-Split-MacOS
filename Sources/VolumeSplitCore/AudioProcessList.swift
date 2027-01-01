import CoreAudio
import Foundation

/// A process known to Core Audio.
public struct AudioProcess: Equatable, Sendable {
    public let objectID: UInt32
    public let pid: pid_t
    public let bundleID: String?

    public init(objectID: UInt32, pid: pid_t, bundleID: String?) {
        self.objectID = objectID
        self.pid = pid
        self.bundleID = bundleID
    }
}

/// Lists the processes known to Core Audio.
public enum AudioProcessList {
    /// Processes whose audio output is currently running.
    /// One call costs about ten milliseconds and needs no permission.
    public static func outputtingProcesses() -> [AudioProcess] {
        processes(onlyOutputting: true)
    }

    /// Every process that has a Core Audio object, playing or not. A browser keeps the
    /// helper processes of its tabs here even while they are silent.
    public static func allProcesses() -> [AudioProcess] {
        processes(onlyOutputting: false)
    }

    private static func processes(onlyOutputting: Bool) -> [AudioProcess] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let objectIDs = HAL.objectIDs(of: system, kAudioHardwarePropertyProcessObjectList)

        return objectIDs.compactMap { objectID in
            if onlyOutputting, HAL.uint32(objectID, kAudioProcessPropertyIsRunningOutput) != 1 {
                return nil
            }
            guard let pid = HAL.pid(objectID) else { return nil }
            return AudioProcess(
                objectID: objectID,
                pid: pid,
                bundleID: HAL.string(objectID, kAudioProcessPropertyBundleID)
            )
        }
    }

    /// True if any of these Core Audio processes is playing sound right now.
    static func isAnyOutputting(_ objectIDs: [UInt32]) -> Bool {
        objectIDs.contains { HAL.uint32($0, kAudioProcessPropertyIsRunningOutput) == 1 }
    }
}
