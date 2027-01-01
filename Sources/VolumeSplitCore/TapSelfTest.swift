import Foundation

/// Headless check of the tap, started with `VolumeSplit --selftest <name> [gain] [seconds]`.
///
/// It taps the playing application whose name contains `<name>`, measures the level before
/// and after the gain, and prints a verdict. Halfway through it halves the gain to check
/// that a live volume change is applied. It lets the tap be verified without opening the menu.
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
}
