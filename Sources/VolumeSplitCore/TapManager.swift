import Darwin
import Foundation

/// Keeps one tap per application that the user has adjusted.
///
/// An application left at 100 % has no tap at all, so an untouched application costs nothing.
public final class TapManager {
    /// Volume factor used by the self-test.
    public static let defaultGain: Float = 0.5

    private struct Entry {
        let group: AppGroup
        let session: TapSession
        var percent: Int
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    /// Converts a slider position (0 to 100, clamped) into an amplitude factor.
    public static func gain(forPercent percent: Int) -> Float {
        Float(min(max(percent, 0), 100)) / 100
    }

    /// Applications that currently have a tap, sorted by name.
    public var tappedGroups: [AppGroup] {
        entries.values.map(\.group).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Volume of an application in percent: 100 when it is not adjusted.
    public func level(of group: AppGroup) -> Int {
        entries[group.path]?.percent ?? 100
    }

    /// Sets the volume of an application. A tap is created the first time the level goes
    /// below 100 % and removed when it comes back to 100 %.
    public func setLevel(_ percent: Int, for group: AppGroup) throws {
        let percent = min(max(percent, 0), 100)

        if var entry = entries[group.path] {
            if percent == 100 {
                entry.session.stop()
                entries.removeValue(forKey: group.path)
                AppLog.info("tap removed, back to 100 %: \(group.name)")
            } else {
                entry.session.setGain(Self.gain(forPercent: percent))
                entry.percent = percent
                entries[group.path] = entry
            }
            return
        }

        guard percent < 100 else { return }
        let session = try TapSession(objectIDs: group.objectIDs, gain: Self.gain(forPercent: percent))
        try session.start()
        entries[group.path] = Entry(group: group, session: session, percent: percent)
        AppLog.info("tap started: \(group.name) pids=\(group.processIDs) level=\(percent) %")
    }

    /// Drops the taps of applications that have quit.
    public func pruneQuitApplications() {
        for (path, entry) in entries where entry.group.processIDs.allSatisfy(Self.hasExited) {
            entry.session.stop()
            entries.removeValue(forKey: path)
            AppLog.info("tap removed, application quit: \(entry.group.name)")
        }
    }

    /// Stops every tap. The original sound of each application comes back.
    public func stopAll() {
        for entry in entries.values { entry.session.stop() }
        entries.removeAll()
    }

    private static func hasExited(_ pid: pid_t) -> Bool {
        kill(pid, 0) != 0 && errno == ESRCH
    }
}
