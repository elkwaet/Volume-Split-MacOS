import CoreAudio
import Darwin
import Foundation

/// Keeps one tap per application that the user has adjusted.
///
/// An application left at 100 % has no tap at all, so an untouched application costs nothing.
/// While at least one tap exists, the manager also keeps it working:
/// - when the output device changes (headphones, HDMI), every tap is rebuilt;
/// - when an application starts a new audio process (a browser tab), the tap is widened;
/// - when a tap captures only silence while its application plays, it is rebuilt.
/// With no tap, none of this runs.
///
/// Use it from the main thread only.
public final class TapManager {
    /// Volume factor used by the self-test.
    public static let defaultGain: Float = 0.5

    private struct Entry {
        var group: AppGroup
        var session: TapSession
        var percent: Int
        var watchdog = TapWatchdog()
        var lastStats = TapStats.zero
    }

    private var entries: [String: Entry] = [:]
    private var listener: HALListener?
    private var currentOutputUID: String?
    private var watchdogTimer: Timer?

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

    /// Core Audio objects captured for an application, for diagnostics and tests.
    public func capturedObjectIDs(of group: AppGroup) -> Set<UInt32> {
        Set(entries[group.path]?.group.objectIDs ?? [])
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
                updateMonitoring()
            } else {
                entry.session.setGain(Self.gain(forPercent: percent))
                entry.percent = percent
                entries[group.path] = entry
            }
            return
        }

        guard percent < 100 else { return }
        // Capture every audio process of the application, playing or not, so that a
        // helper that starts playing later is already covered.
        let members = Self.fullGroup(matching: group) ?? group
        let session = try TapSession(objectIDs: members.objectIDs, gain: Self.gain(forPercent: percent))
        try session.start()
        entries[group.path] = Entry(group: members, session: session, percent: percent)
        AppLog.info("tap started: \(group.name) pids=\(members.processIDs) level=\(percent) %")
        updateMonitoring()
    }

    /// Drops the taps of applications that have quit.
    public func pruneQuitApplications() {
        var removed = false
        for (path, entry) in entries where entry.group.processIDs.allSatisfy(Self.hasExited) {
            entry.session.stop()
            entries.removeValue(forKey: path)
            AppLog.info("tap removed, application quit: \(entry.group.name)")
            removed = true
        }
        if removed { updateMonitoring() }
    }

    /// Rebuilds every tap, for example after the output device changed or the Mac woke up.
    public func rebuildAll(reason: String) {
        for path in Array(entries.keys) { rebuild(path, group: nil, reason: reason) }
    }

    /// Stops every tap. The original sound of each application comes back.
    public func stopAll() {
        for entry in entries.values { entry.session.stop() }
        entries.removeAll()
        updateMonitoring()
    }

    // MARK: - Keeping taps working

    /// Starts the listeners and the watchdog while there are taps, stops them otherwise.
    private func updateMonitoring() {
        if entries.isEmpty {
            listener = nil
            watchdogTimer?.invalidate()
            watchdogTimer = nil
            return
        }
        if listener == nil {
            currentOutputUID = HAL.defaultOutputDeviceUID()
            listener = HALListener(
                selectors: [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyProcessObjectList]
            ) { [weak self] in
                self?.audioConfigurationChanged()
            }
        }
        if watchdogTimer == nil {
            watchdogTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.watchdogTick()
            }
        }
    }

    /// The output device or the list of audio processes changed.
    private func audioConfigurationChanged() {
        pruneQuitApplications()
        guard !entries.isEmpty else { return }

        // A new output device invalidates every aggregate device, so rebuild everything.
        if HAL.defaultOutputDeviceUID() != currentOutputUID {
            currentOutputUID = HAL.defaultOutputDeviceUID()
            rebuildAll(reason: "output device changed")
            return
        }
        refreshMembership()
    }

    /// Widens (or narrows) each tap to the audio processes its application owns now.
    public func refreshMembership() {
        let groups = AppGrouper.groups(for: AudioProcessList.allProcesses())
        for (path, entry) in entries {
            guard let current = groups.first(where: { $0.path == path }) else { continue }
            if Set(current.objectIDs) != Set(entry.group.objectIDs) {
                rebuild(path, group: current, reason: "audio processes of \(entry.group.name) changed")
            }
        }
    }

    private func watchdogTick() {
        for (path, var entry) in entries {
            let stats = entry.session.stats()
            let energy = stats.inputSquareSum - entry.lastStats.inputSquareSum
            entry.lastStats = stats
            let outputting = AudioProcessList.isAnyOutputting(entry.group.objectIDs)
            let rebuildNow = entry.watchdog.tick(inputEnergy: energy, processIsOutputting: outputting)
            entries[path] = entry
            if rebuildNow {
                rebuild(path, group: nil, reason: "silent capture while \(entry.group.name) plays")
            }
        }
    }

    /// Replaces the session of an application. The new tap is running before the old one
    /// stops, so the original sound is never heard at full volume in between.
    private func rebuild(_ path: String, group newGroup: AppGroup?, reason: String) {
        guard var entry = entries[path] else { return }
        let group = newGroup ?? Self.fullGroup(matching: entry.group) ?? entry.group
        do {
            let session = try TapSession(objectIDs: group.objectIDs, gain: Self.gain(forPercent: entry.percent))
            try session.start()
            let old = entry.session
            entry.session = session
            entry.group = group
            entry.watchdog = TapWatchdog()
            entry.lastStats = .zero
            entries[path] = entry
            old.stop()
            AppLog.info("tap rebuilt (\(reason)): \(group.name) objects=\(group.objectIDs)")
        } catch {
            AppLog.info("tap rebuild failed (\(reason)) for \(group.name): \(error)")
        }
    }

    // MARK: - Helpers

    /// The application with all its audio processes, playing or not.
    private static func fullGroup(matching group: AppGroup) -> AppGroup? {
        AppGrouper.groups(for: AudioProcessList.allProcesses()).first { $0.path == group.path }
    }

    private static func hasExited(_ pid: pid_t) -> Bool {
        kill(pid, 0) != 0 && errno == ESRCH
    }
}
