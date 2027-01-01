import Testing
@testable import VolumeSplitCore

@Suite struct TapManagerTests {
    @Test func gainIsThePercentageAsAFactor() {
        #expect(TapManager.gain(forPercent: 0) == 0)
        #expect(TapManager.gain(forPercent: 50) == 0.5)
        #expect(TapManager.gain(forPercent: 100) == 1)
    }

    @Test func gainIsClampedToTheSliderRange() {
        #expect(TapManager.gain(forPercent: -20) == 0)
        #expect(TapManager.gain(forPercent: 250) == 1)
    }

    @Test func anApplicationThatWasNeverAdjustedIsAtFullVolume() {
        let manager = TapManager()
        let group = AppGroup(path: "/Applications/VLC.app", name: "VLC", processIDs: [1], objectIDs: [1])
        #expect(manager.level(of: group) == 100)
        #expect(manager.tappedGroups.isEmpty)
    }

    @Test func leavingAnUnadjustedApplicationAtFullVolumeCreatesNoTap() throws {
        let manager = TapManager()
        let group = AppGroup(path: "/Applications/VLC.app", name: "VLC", processIDs: [1], objectIDs: [1])
        try manager.setLevel(100, for: group)
        #expect(manager.tappedGroups.isEmpty)
    }
}
