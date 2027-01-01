import Foundation
import Testing
@testable import VolumeSplitCore

@Suite struct TapManagerTests {
    /// A throwaway preferences store, so that tests never touch the real saved levels.
    private static func makeDefaults() -> UserDefaults {
        let suite = "VolumeSplitTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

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
        let manager = TapManager(defaults: Self.makeDefaults())
        let group = AppGroup(path: "/Applications/VLC.app", name: "VLC", processIDs: [1], objectIDs: [1])
        #expect(manager.level(of: group) == 100)
        #expect(manager.tappedGroups.isEmpty)
    }

    @Test func leavingAnUnadjustedApplicationAtFullVolumeCreatesNoTap() throws {
        let manager = TapManager(defaults: Self.makeDefaults())
        let group = AppGroup(path: "/Applications/VLC.app", name: "VLC", processIDs: [1], objectIDs: [1])
        try manager.setLevel(100, for: group)
        #expect(manager.tappedGroups.isEmpty)
    }

    @Test func settingFullVolumeForgetsTheSavedLevel() throws {
        let defaults = Self.makeDefaults()
        defaults.set(["/Applications/VLC.app": 30, "/Applications/Other.app": 60], forKey: "levels")
        let manager = TapManager(defaults: defaults)
        let vlc = AppGroup(path: "/Applications/VLC.app", name: "VLC", processIDs: [1], objectIDs: [1])

        #expect(manager.savedLevels["/Applications/VLC.app"] == 30)
        try manager.setLevel(100, for: vlc)

        #expect(manager.savedLevels["/Applications/VLC.app"] == nil)
        #expect(manager.savedLevels["/Applications/Other.app"] == 60)
    }
}
