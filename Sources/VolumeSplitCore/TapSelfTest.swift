import Foundation

/// Headless checks of the tap, started from the command line so that they can run without
/// opening the menu:
///
///     VolumeSplit --selftest <name> [gain] [seconds]
///         taps the playing application whose name contains <name>, measures the level before
///         and after the gain, halves the gain halfway through and prints a verdict;
///     VolumeSplit --selftest-late
///         taps a `say` process, starts a second one and checks that the tap widens to cover it;
///     VolumeSplit --selftest-watchdog <silent audio file>
///         taps a process playing digital silence and checks that rebuilds stop at their cap;
///     VolumeSplit --selftest-restore
///         lowers a `say` process, drops every tap, and checks that the saved volume is applied again.
public enum TapSelfTest {
    /// Returns the process exit code: 0 success, 1 failure, 2 usage or no matching application.
    public static func run(arguments: [String]) -> Int32 {
        AppLog.echoToStandardOutput = true

        guard let target = arguments.first, !target.hasPrefix("-") else {
            AppLog.info("usage: VolumeSplit --selftest <application name> [gain 0...1, default 0.5] [seconds, default 8]")
            return 2
        }
        let gain = arguments.count > 1 ? Float(arguments[1]) ?? TapManager.defaultGain : TapManager.defaultGain
        let seconds = max(arguments.count > 2 ? Int(arguments[2]) ?? 8 : 8, 1)
        // The gain is halved after this second; the checks skip two seconds after the change.
        let changeSecond = seconds >= 8 ? seconds / 2 : nil

        if AudioPermission.current() == .denied {
            AppLog.info("selftest: FAIL, the audio permission is denied for this app (\(TapError.permissionDenied))")
            return 1
        }

        let groups = AppGrouper.groups(for: AudioProcessList.outputtingProcesses())
        AppLog.info("selftest: playing applications: \(groups.map(\.name))")
        guard let group = groups.first(where: { $0.name.localizedCaseInsensitiveContains(target) }) else {
            AppLog.info("selftest: no playing application matches '\(target)'")
            return 2
        }

        do {
            let session = try TapSession(objectIDs: group.objectIDs, gain: gain)
            try session.start()
            AppLog.info("selftest: tapping \(group.name) \(group.processIDs) at gain \(gain) for \(seconds) s")

            var previous = session.stats()
            var firstPhase: [(input: Double, output: Double)] = []
            var secondPhase: [(input: Double, output: Double)] = []

            for second in 1...seconds {
                if second == (changeSecond ?? -1) + 1 {
                    session.setGain(gain / 2)
                    AppLog.info("selftest: gain changed to \(gain / 2)")
                }
                Thread.sleep(forTimeInterval: 1)
                let now = session.stats()
                let samples = now.samples - previous.samples
                let input = samples > 0 ? ((now.inputSquareSum - previous.inputSquareSum) / Double(samples)).squareRoot() : 0
                let output = samples > 0 ? ((now.outputSquareSum - previous.outputSquareSum) / Double(samples)).squareRoot() : 0
                AppLog.info(String(
                    format: "selftest: t=%ds callbacks=%d in=%.4f out=%.4f mismatches=%d",
                    second, now.callbacks - previous.callbacks, input, output, now.mismatches
                ))
                previous = now

                if let changeSecond {
                    if second <= changeSecond { firstPhase.append((input, output)) }
                    else if second > changeSecond + 2 { secondPhase.append((input, output)) }
                } else {
                    firstPhase.append((input, output))
                }
            }

            let total = session.stats()
            session.stop()

            func ratio(_ phase: [(input: Double, output: Double)]) -> Double? {
                let input = phase.reduce(0) { $0 + $1.input }
                let output = phase.reduce(0) { $0 + $1.output }
                return input > 0 ? output / input : nil
            }

            let received = total.callbacks > 0 && total.inputRMS > 0
            let firstRatio = ratio(firstPhase)
            let firstOK = firstRatio.map { abs($0 - Double(gain)) < 0.02 } ?? false
            var secondOK = true
            var secondRatio: Double?
            if changeSecond != nil {
                secondRatio = ratio(secondPhase)
                secondOK = secondRatio.map { abs($0 - Double(gain) / 2) < 0.02 } ?? false
            }

            AppLog.info(String(
                format: "selftest: ratio before change=%.3f (expected %.3f), after change=%@ (expected %.3f), mismatches=%d",
                firstRatio ?? 0, gain,
                secondRatio.map { String(format: "%.3f", $0) } ?? "n/a",
                gain / 2, total.mismatches
            ))
            if received && firstOK && secondOK && total.mismatches == 0 {
                AppLog.info("selftest: PASS")
                return 0
            }
            AppLog.info("selftest: FAIL (audio received: \(received), gain applied: \(firstOK), live change applied: \(secondOK))")
            return 1
        } catch {
            AppLog.info("selftest: FAIL, \(error)")
            return 1
        }
    }

    /// A `say` started from here belongs to this app in the process tree, so it is found
    /// through its process id rather than its name.
    private final class SayRig {
        var spawned: [Process] = []

        func speak(_ text: String) -> Process? {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/say")
            process.arguments = ["-v", "Daniel", text]
            do { try process.run() } catch { return nil }
            spawned.append(process)
            return process
        }

        func waitForGroup(of process: Process) -> AppGroup? {
            for _ in 0..<40 {
                Thread.sleep(forTimeInterval: 0.25)
                let groups = AppGrouper.groups(for: AudioProcessList.outputtingProcesses())
                if let group = groups.first(where: { $0.processIDs.contains(process.processIdentifier) }) {
                    return group
                }
            }
            return nil
        }

        func finish() {
            spawned.forEach { if $0.isRunning { $0.terminate() } }
        }
    }

    private static let longSentence =
        "Self test voice. One, two, three, four, five, six, seven, eight, nine, ten, eleven, twelve, thirteen, fourteen, fifteen."

    private static func makeTestDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "VolumeSplitSelfTest")!
        defaults.removePersistentDomain(forName: "VolumeSplitSelfTest")
        return defaults
    }

    /// Starts a second `say` while the first one is tapped, and checks that the tap covers both.
    public static func runLateProcess() -> Int32 {
        AppLog.echoToStandardOutput = true
        let manager = TapManager(defaults: makeTestDefaults())
        let rig = SayRig()
        defer {
            onMain { manager.stopAll() }
            rig.finish()
            UserDefaults.standard.removePersistentDomain(forName: "VolumeSplitSelfTest")
        }

        guard let firstSay = rig.speak(longSentence), let first = rig.waitForGroup(of: firstSay) else {
            AppLog.info("selftest-late: the first say never appeared in the playing list")
            return 2
        }

        do {
            try onMain { try manager.setLevel(50, for: first) }
        } catch {
            AppLog.info("selftest-late: FAIL, \(error)")
            return 1
        }
        let before = onMain { manager.capturedObjectIDs(of: first) }
        AppLog.info("selftest-late: tapped objects before: \(before.sorted())")

        _ = rig.speak("Second voice, started late. Twenty, nineteen, eighteen, seventeen, sixteen, fifteen, fourteen, thirteen.")

        var after = before
        for _ in 0..<40 where after.count <= before.count {
            Thread.sleep(forTimeInterval: 0.25)
            after = onMain { manager.capturedObjectIDs(of: first) }
        }
        AppLog.info("selftest-late: tapped objects after: \(after.sorted())")

        if after.count > before.count {
            AppLog.info("selftest-late: PASS (the tap now covers the late process)")
            return 0
        }
        AppLog.info("selftest-late: FAIL (the tap did not widen)")
        return 1
    }

    /// Lowers an application, forgets every tap (as when the app quits), then checks that a new
    /// manager brings the saved volume back on its own.
    public static func runRestore() -> Int32 {
        AppLog.echoToStandardOutput = true
        let defaults = makeTestDefaults()
        let rig = SayRig()
        var managers: [TapManager] = []
        defer {
            onMain { managers.forEach { $0.stopAll() } }
            rig.finish()
            UserDefaults.standard.removePersistentDomain(forName: "VolumeSplitSelfTest")
        }

        guard let say = rig.speak(longSentence), let group = rig.waitForGroup(of: say) else {
            AppLog.info("selftest-restore: the say process never appeared in the playing list")
            return 2
        }

        do {
            let first = TapManager(defaults: defaults)
            managers.append(first)
            try onMain { try first.setLevel(40, for: group) }
            AppLog.info("selftest-restore: level set to 40, saved: \(first.savedLevels)")
            onMain { first.stopAll() }

            // A brand new manager, as after a relaunch of the app.
            let second = TapManager(defaults: defaults)
            managers.append(second)
            onMain { second.restoreSavedLevels() }
            let level = onMain { second.level(of: group) }
            let captured = onMain { second.capturedObjectIDs(of: group) }
            AppLog.info("selftest-restore: after restore level=\(level), captured objects=\(captured.sorted())")

            if level == 40 && !captured.isEmpty {
                AppLog.info("selftest-restore: PASS (the saved volume was applied again)")
                return 0
            }
            AppLog.info("selftest-restore: FAIL")
            return 1
        } catch {
            AppLog.info("selftest-restore: FAIL, \(error)")
            return 1
        }
    }

    /// Taps a process that plays pure digital silence and checks that the watchdog gives up
    /// after its cap instead of rebuilding the tap forever.
    public static func runWatchdog(silentFile: String) -> Int32 {
        AppLog.echoToStandardOutput = true
        let manager = TapManager(defaults: makeTestDefaults())
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        process.arguments = [silentFile]
        defer {
            onMain { manager.stopAll() }
            if process.isRunning { process.terminate() }
            UserDefaults.standard.removePersistentDomain(forName: "VolumeSplitSelfTest")
        }
        do { try process.run() } catch {
            AppLog.info("selftest-watchdog: could not start afplay: \(error)")
            return 2
        }

        let rig = SayRig()
        guard let group = rig.waitForGroup(of: process) else {
            AppLog.info("selftest-watchdog: afplay never appeared in the playing list")
            return 2
        }
        do {
            try onMain { try manager.setLevel(50, for: group) }
        } catch {
            AppLog.info("selftest-watchdog: FAIL, \(error)")
            return 1
        }

        Thread.sleep(forTimeInterval: 16)
        let afterCap = onMain { manager.watchdogRebuilds(of: group) }
        Thread.sleep(forTimeInterval: 8)
        let later = onMain { manager.watchdogRebuilds(of: group) }
        AppLog.info("selftest-watchdog: consecutive rebuilds after 16 s: \(afterCap), after 24 s: \(later)")

        if afterCap == TapWatchdog.maxConsecutiveRebuilds && later == afterCap {
            AppLog.info("selftest-watchdog: PASS (the watchdog stopped at its cap)")
            return 0
        }
        AppLog.info("selftest-watchdog: FAIL")
        return 1
    }

    /// Runs a block on the main thread, where the run loop delivers the Core Audio events.
    private static func onMain<T>(_ work: () throws -> T) rethrows -> T {
        try DispatchQueue.main.sync(execute: work)
    }
}
