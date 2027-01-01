import Testing
@testable import VolumeSplitCore

@Suite struct TapWatchdogTests {
    @Test func soundResetsTheCounters() {
        var watchdog = TapWatchdog()
        let first = watchdog.tick(inputEnergy: 0, processIsOutputting: true)
        let second = watchdog.tick(inputEnergy: 1.5, processIsOutputting: true)
        #expect(!first)
        #expect(!second)
        #expect(watchdog.silentTicks == 0)
    }

    @Test func aSilentCaptureWhileTheAppPlaysTriggersARebuildAfterThreeSeconds() {
        var watchdog = TapWatchdog()
        let first = watchdog.tick(inputEnergy: 0, processIsOutputting: true)
        let second = watchdog.tick(inputEnergy: 0, processIsOutputting: true)
        let third = watchdog.tick(inputEnergy: 0, processIsOutputting: true)
        #expect(!first)
        #expect(!second)
        #expect(third)
    }

    @Test func silenceFromAnIdleAppIsNotAProblem() {
        var watchdog = TapWatchdog()
        var rebuilds = 0
        for _ in 0..<10 where watchdog.tick(inputEnergy: 0, processIsOutputting: false) {
            rebuilds += 1
        }
        #expect(rebuilds == 0)
    }

    @Test func rebuildsAreCappedUntilSoundComesBack() {
        var watchdog = TapWatchdog()
        var rebuilds = 0
        for _ in 0..<30 where watchdog.tick(inputEnergy: 0, processIsOutputting: true) {
            rebuilds += 1
        }
        #expect(rebuilds == TapWatchdog.maxConsecutiveRebuilds)

        _ = watchdog.tick(inputEnergy: 2, processIsOutputting: true)
        #expect(watchdog.rebuilds == 0)
    }

    @Test func theCapHoldsWhenEveryRebuildIsReportedDone() {
        // Reproduces the manager: after each rebuild asked by the watchdog, it calls rebuildDone().
        var watchdog = TapWatchdog()
        var rebuilds = 0
        for _ in 0..<60 where watchdog.tick(inputEnergy: 0, processIsOutputting: true) {
            watchdog.rebuildDone()
            rebuilds += 1
        }
        #expect(rebuilds == TapWatchdog.maxConsecutiveRebuilds)
    }
}
