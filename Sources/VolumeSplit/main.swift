import AppKit
import VolumeSplitCore

// Headless verification mode: `VolumeSplit --selftest <name> [gain] [seconds]`.
// It runs the tap check and exits without showing anything.
let arguments = Array(CommandLine.arguments.dropFirst())

// `VolumeSplit --permission` prints the state of the audio permission and exits.
if arguments.first == "--permission" {
    print("\(AudioPermission.current()) (raw \(AudioPermission.rawValue().map(String.init) ?? "n/a"))")
    exit(0)
}

// `VolumeSplit --diagnostics` prints the same report as the "Copy diagnostics" menu entry.
if arguments.first == "--diagnostics" {
    let playing = AppGrouper.groups(for: AudioProcessList.outputtingProcesses()).map(\.name)
    print(Diagnostics.makeReport(
        appVersion: AppInfo.versionString(from: Bundle.main.infoDictionary),
        adjustedLines: [],
        playingApps: playing
    ))
    exit(0)
}

// Menu bar only application: no Dock icon, no main window.
let application = NSApplication.shared
application.setActivationPolicy(.accessory)

if let mode = arguments.first, ["--selftest", "--selftest-late", "--selftest-restore", "--selftest-watchdog"].contains(mode) {
    // The test runs off the main thread while the main run loop spins, so that macOS
    // can show the audio permission prompt and deliver its events if it needs to.
    DispatchQueue.global().async {
        if mode == "--selftest-late" {
            exit(TapSelfTest.runLateProcess())
        }
        if mode == "--selftest-watchdog" {
            exit(TapSelfTest.runWatchdog(silentFile: arguments.count > 1 ? arguments[1] : ""))
        }
        if mode == "--selftest-restore" {
            exit(TapSelfTest.runRestore())
        }
        exit(TapSelfTest.run(arguments: Array(arguments.dropFirst())))
    }
    application.run()
} else {
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
