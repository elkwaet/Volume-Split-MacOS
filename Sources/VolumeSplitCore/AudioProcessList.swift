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

/// Lists the processes that are playing sound right now.
public enum AudioProcessList {
    /// Processes whose audio output is currently running.
    /// One call costs about ten milliseconds and needs no permission.
    public static func outputtingProcesses() -> [AudioProcess] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let objectIDs = HAL.objectIDs(of: system, kAudioHardwarePropertyProcessObjectList)

        return objectIDs.compactMap { objectID in
            guard HAL.uint32(objectID, kAudioProcessPropertyIsRunningOutput) == 1,
                  let pid = HAL.pid(objectID) else {
                return nil
            }
            return AudioProcess(
                objectID: objectID,
                pid: pid,
                bundleID: HAL.string(objectID, kAudioProcessPropertyBundleID)
            )
        }
    }
}
