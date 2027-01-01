import Foundation

/// Decides when a tap that has gone silent must be rebuilt.
///
/// Core Audio sometimes leaves a tap running but empty: the application plays, yet the tap
/// reads only zeros. Only a full rebuild fixes it. Genuine digital silence looks the same, so
/// the number of consecutive rebuilds is capped and starts again when real sound comes back.
struct TapWatchdog {
    /// Seconds of silent capture, while the application is playing, before a rebuild.
    static let silentTicksBeforeRebuild = 3
    /// Rebuilds attempted in a row before giving up until sound is seen again.
    static let maxConsecutiveRebuilds = 3

    private(set) var silentTicks = 0
    private(set) var rebuilds = 0

    /// Called once a second with what the tap captured during that second.
    /// Returns true when the tap should be rebuilt now.
    mutating func tick(inputEnergy: Double, processIsOutputting: Bool) -> Bool {
        guard processIsOutputting else {
            silentTicks = 0
            rebuilds = 0
            return false
        }
        if inputEnergy > 0 {
            silentTicks = 0
            rebuilds = 0
            return false
        }
        silentTicks += 1
        guard silentTicks >= Self.silentTicksBeforeRebuild, rebuilds < Self.maxConsecutiveRebuilds else {
            return false
        }
        silentTicks = 0
        rebuilds += 1
        return true
    }

    /// Called after a rebuild that the watchdog itself asked for. The count of consecutive
    /// rebuilds is kept, otherwise the cap could never be reached.
    mutating func rebuildDone() {
        silentTicks = 0
    }
}
