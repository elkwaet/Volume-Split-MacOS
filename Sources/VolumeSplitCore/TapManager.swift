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
/// With no tap, and no saved level waiting for its application, none of this runs.
///
/// Levels chosen by the user are saved, and applied again when the application is back.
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
    private var restoreRetriesPending = false
    private var watchdogTimer: Timer?
    private let defaults: UserDefaults
    private static let savedLevelsKey = "levels"

    /// `defaults` holds the saved levels; tests and self-tests pass their own suite.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Levels saved for applications, below 100 %, by application path.
    public var savedLevels: [String: Int] {
        defaults.dictionary(forKey: Self.savedLevelsKey) as? [String: Int] ?? [:]
    }

    private func save(_ percent: Int, forPath path: String) {
        var levels = savedLevels
        if percent >= 100 { levels.removeValue(forKey: path) } else { levels[path] = percent }
        defaults.set(levels, forKey: Self.savedLevelsKey)
    }

    /// Converts a slider position (0 to 100, clamped) into an amplitude factor.
    public static func gain(forPercent percent: Int) -> Float {
        Float(min(max(percent, 0), 100)) / 100
    }

    /// Applications that currently have a tap, sorted by name.
    public var tappedGroups: [AppGroup] {
        entries.values.map(\.group).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Volume of an application in percent. An application that has no tap right now still
    /// shows the volume the user chose for it, because it is applied again as soon as it plays.
    /// 100 when it was never adjusted.
    public func level(of group: AppGroup) -> Int {
        entries[group.path]?.percent ?? savedLevels[group.path] ?? 100
    }

    /// Consecutive rebuilds triggered by a silent capture, for diagnostics and tests.
    public func watchdogRebuilds(of group: AppGroup) -> Int {
        entries[group.path]?.watchdog.rebuilds ?? 0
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
            save(percent, forPath: group.path)
            return
        }

        guard percent < 100 else {
            save(percent, forPath: group.path)
            return
        }
        // Never capture without the permission: the capture would be silent and the
        // application would be muted for nothing.
        guard AudioPermission.current() != .denied else { throw TapError.permissionDenied }
        // Capture every audio process of the application, playing or not, so that a
        // helper that starts playing later is already covered.
        let members = Self.fullGroup(matching: group) ?? group
        let session = try TapSession(objectIDs: members.objectIDs, gain: Self.gain(forPercent: percent))
        try session.start()
        entries[group.path] = Entry(group: members, session: session, percent: percent)
        save(percent, forPath: group.path)
        AppLog.info("tap started: \(group.name) pids=\(members.processIDs) level=\(percent) %")
        updateMonitoring()
    }

    /// Applies the saved levels to the applications that are running now.
    /// Called at launch, and again whenever an application starts using audio.
    ///
    /// At launch, only if the permission is known to be granted, so that macOS never asks for it
    /// unexpectedly when the app starts. Later, as long as it is not denied: the permission
    /// reading of a running process can be out of date right after the user answered the
    /// question, so an undecided state must not stop a volume from being restored.
    public func restoreSavedLevels(atLaunch: Bool = false) {
        let saved = savedLevels
        let allowed: [AudioPermission] = atLaunch ? [.authorized, .unknown] : [.authorized, .unknown, .notDetermined]
        if !saved.isEmpty, allowed.contains(AudioPermission.current()) {
            let groups = AppGrouper.groups(for: AudioProcessList.allProcesses())
            for group in groups where entries[group.path] == nil {
                guard let level = saved[group.path] else { continue }
                do {
                    try setLevel(level, for: group)
                } catch {
                    AppLog.info("could not restore \(level) % for \(group.name): \(error)")
                }
            }
        }
        updateMonitoring()
    }

    /// One line per adjusted application, for the diagnostics.
    public var summaryLines: [String] {
        entries.values
            .sorted { $0.group.name < $1.group.name }
            .map { "\($0.group.name): \($0.percent) %, audio objects \($0.group.objectIDs)" }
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

    /// Starts the listeners while there are taps or saved levels to apply, and the watchdog
    /// while there are taps. Stops them otherwise.
    private func updateMonitoring() {
        if entries.isEmpty {
            watchdogTimer?.invalidate()
            watchdogTimer = nil
        }
        if entries.isEmpty && savedLevels.isEmpty {
            listener = nil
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
        if watchdogTimer == nil, !entries.isEmpty {
            watchdogTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.watchdogTick()
            }
        }
    }

    /// The output device or the list of audio processes changed.
    private func audioConfigurationChanged() {
        pruneQuitApplications()
        restoreSavedLevels()
        scheduleRestoreRetries()
        guard !entries.isEmpty else { return }

        // A new output device invalidates every aggregate device, so rebuild everything.
        if HAL.defaultOutputDeviceUID() != currentOutputUID {
            currentOutputUID = HAL.defaultOutputDeviceUID()
            rebuildAll(reason: "output device changed")
            return
        }
        refreshMembership()
    }

    /// A new audio process is announced before its details can be read, and a command line tool
    /// such as `say` only starts playing a moment later. Look again a few times, so that a
    /// saved volume is applied as soon as the process can be identified.
    private func scheduleRestoreRetries() {
        guard !savedLevels.isEmpty, !restoreRetriesPending else { return }
        restoreRetriesPending = true
        let delays: [TimeInterval] = [0.3, 1.0, 2.5]
        for (index, delay) in delays.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.restoreSavedLevels()
                if index == delays.count - 1 { self.restoreRetriesPending = false }
            }
        }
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
        // The permission can be withdrawn while taps are running: give the sound back at once.
        if !entries.isEmpty, AudioPermission.current() == .denied {
            AppLog.info("audio permission withdrawn: every tap stopped")
            stopAll()
            return
        }
        for (path, var entry) in entries {
            let stats = entry.session.stats()
            let energy = stats.inputSquareSum - entry.lastStats.inputSquareSum
            entry.lastStats = stats
            let outputting = AudioProcessList.isAnyOutputting(entry.group.objectIDs)
            let rebuildNow = entry.watchdog.tick(inputEnergy: energy, processIsOutputting: outputting)
            entries[path] = entry
            if rebuildNow {
                rebuild(path, group: nil, reason: "silent capture while \(entry.group.name) plays", askedByWatchdog: true)
            }
        }
    }

    /// Replaces the session of an application. The new tap is running before the old one
    /// stops, so the original sound is never heard at full volume in between.
    private func rebuild(_ path: String, group newGroup: AppGroup?, reason: String, askedByWatchdog: Bool = false) {
        guard var entry = entries[path] else { return }
        let group = newGroup ?? Self.fullGroup(matching: entry.group) ?? entry.group
        do {
            let session = try TapSession(objectIDs: group.objectIDs, gain: Self.gain(forPercent: entry.percent))
            try session.start()
            let old = entry.session
            entry.session = session
            entry.group = group
            if askedByWatchdog {
                entry.watchdog.rebuildDone()
            } else {
                entry.watchdog = TapWatchdog()
            }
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
