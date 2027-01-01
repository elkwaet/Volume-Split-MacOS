import AppKit
import VolumeSplitCore

// Headless verification mode: `VolumeSplit --selftest <name> [gain] [seconds]`.
// It runs the tap check and exits without showing anything.
let arguments = Array(CommandLine.arguments.dropFirst())

// Menu bar only application: no Dock icon, no main window.
let application = NSApplication.shared
application.setActivationPolicy(.accessory)

if arguments.first == "--selftest" || arguments.first == "--selftest-late" {
    // The test runs off the main thread while the main run loop spins, so that macOS
    // can show the audio permission prompt and deliver its events if it needs to.
    DispatchQueue.global().async {
        if arguments.first == "--selftest-late" {
            exit(TapSelfTest.runLateProcess())
        }
        exit(TapSelfTest.run(arguments: Array(arguments.dropFirst())))
    }
    application.run()
} else {
    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}
