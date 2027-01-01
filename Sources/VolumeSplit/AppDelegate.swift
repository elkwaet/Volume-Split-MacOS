import AppKit
import ServiceManagement
import VolumeSplitCore

/// Owns the menu bar item. The menu lists the applications that are playing sound,
/// each with a slider that sets its volume from 0 to 100 %.
///
/// Nothing runs in the background: the list is read when the menu opens and
/// refreshed once a second only while the menu stays open.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var termSource: DispatchSourceSignal?
    private var intSource: DispatchSourceSignal?
    private var refreshTimer: Timer?
    private var shownGroups: [AppGroup]?
    private var iconCache: [String: NSImage] = [:]
    private var lastError: String?
    private var volumeBeforeMute: [String: Int] = [:]
    private let taps = TapManager()

    private static let iconSize = NSSize(width: 18, height: 18)

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppLog.info("started, version \(AppInfo.versionString(from: Bundle.main.infoDictionary))")
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = item.button {
            // The project's own icon when the bundle carries one, a system speaker otherwise.
            let image = NSImage(named: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: AppInfo.displayName)
            image?.isTemplate = true
            image?.accessibilityDescription = AppInfo.displayName
            button.image = image
        }

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item

        // Bring back the volumes chosen in a previous session.
        taps.restoreSavedLevels(atLaunch: true)

        // After a sleep the audio hardware may have changed: rebuild the taps.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.taps.rebuildAll(reason: "wake from sleep")
        }

        // `kill` (SIGTERM) and Ctrl-C quit normally, so that every application gets its sound back.
        for signalNumber in [SIGTERM, SIGINT] {
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            if signalNumber == SIGTERM { termSource = source } else { intSource = source }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Give every application its normal sound back.
        taps.stopAll()
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        rebuild(menu, force: true)

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self, weak menu] _ in
            guard let self, let menu else { return }
            self.rebuild(menu, force: false)
        }
        // The common mode keeps the timer running while the menu is being tracked.
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: - Menu content

    /// Playing applications, plus the adjusted ones that are silent for the moment,
    /// so that an adjusted application can always be restored.
    private func currentGroups() -> [AppGroup] {
        taps.pruneQuitApplications()
        let playing = AppGrouper.groups(for: AudioProcessList.outputtingProcesses())
        let shown = Set(playing.map(\.path))
        let silentAdjusted = taps.tappedGroups.filter { !shown.contains($0.path) }
        return (playing + silentAdjusted).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Rebuilds the menu. Unless `force` is set, it does nothing when the list of applications
    /// has not changed, so a slider being dragged is never replaced under the user's hand.
    private func rebuild(_ menu: NSMenu, force: Bool) {
        let groups = currentGroups()
        if !force, groups == shownGroups { return }
        shownGroups = groups

        menu.removeAllItems()

        let titleItem = NSMenuItem(
            title: AppInfo.menuTitle(from: Bundle.main.infoDictionary),
            action: nil,
            keyEquivalent: ""
        )
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        if groups.isEmpty {
            let emptyItem = NSMenuItem(title: "No application is playing sound", action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            menu.addItem(emptyItem)
        } else {
            for group in groups {
                let row = MixerRowView(
                    name: group.name,
                    icon: icon(forAppAt: group.path),
                    percent: taps.level(of: group)
                )
                row.onChange = { [weak self, weak row] percent in
                    guard let self, let row else { return }
                    if !self.setLevel(percent, for: group) {
                        // The volume could not be changed: show the slider where it really is.
                        row.setPercent(self.taps.level(of: group))
                    }
                }
                row.onMuteToggle = { [weak self, weak row] in
                    guard let self, let row else { return }
                    let target: Int
                    if row.percent > 0 {
                        self.volumeBeforeMute[group.path] = row.percent
                        target = 0
                    } else {
                        target = self.volumeBeforeMute[group.path] ?? 100
                    }
                    if self.setLevel(target, for: group) {
                        row.setPercent(target)
                    }
                }
                let item = NSMenuItem()
                item.view = row
                menu.addItem(item)
            }
        }

        if AudioPermission.current() == .denied {
            menu.addItem(.separator())
            let warning = NSMenuItem(title: "Audio permission missing: volumes cannot be changed", action: nil, keyEquivalent: "")
            warning.isEnabled = false
            menu.addItem(warning)
            let open = NSMenuItem(title: "Open System Settings… (then restart the app)", action: #selector(openAudioSettings), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
        } else if let lastError {
            menu.addItem(.separator())
            let errorItem = NSMenuItem(title: lastError, action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }

        menu.addItem(.separator())

        let loginItem = NSMenuItem(title: "Launch at login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(loginItem)

        let diagnosticsItem = NSMenuItem(
            title: "Copy diagnostics", action: #selector(copyDiagnostics), keyEquivalent: ""
        )
        diagnosticsItem.target = self
        menu.addItem(diagnosticsItem)

        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "Quit \(AppInfo.displayName)",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
            lastError = service.status == .requiresApproval
                ? "Allow Volume Split in System Settings > General > Login Items" : nil
        } catch {
            lastError = "Launch at login failed: \(error.localizedDescription)"
            AppLog.info("launch at login failed: \(error)")
        }
        shownGroups = nil
    }

    @objc private func copyDiagnostics() {
        let playing = AppGrouper.groups(for: AudioProcessList.outputtingProcesses()).map(\.name)
        let report = Diagnostics.makeReport(
            appVersion: AppInfo.versionString(from: Bundle.main.infoDictionary),
            adjustedLines: taps.summaryLines,
            playingApps: playing
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        AppLog.info("diagnostics copied to the clipboard")
    }

    @objc private func openAudioSettings() {
        NSWorkspace.shared.open(AudioPermission.settingsURL)
    }

    /// Returns false when the volume could not be changed.
    @discardableResult
    private func setLevel(_ percent: Int, for group: AppGroup) -> Bool {
        do {
            try taps.setLevel(percent, for: group)
            lastError = nil
            return true
        } catch {
            lastError = "Could not adjust \(group.name): \(error)"
            AppLog.info("setLevel failed for \(group.name): \(error)")
            shownGroups = nil
            return false
        }
    }

    private func icon(forAppAt path: String) -> NSImage {
        if let cached = iconCache[path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = Self.iconSize
        iconCache[path] = image
        return image
    }
}
