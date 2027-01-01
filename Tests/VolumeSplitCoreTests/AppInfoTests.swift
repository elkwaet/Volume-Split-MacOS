import Testing
@testable import VolumeSplitCore

@Suite struct AppInfoTests {
    @Test func versionStringReadsInfoDictionary() {
        let info: [String: Any] = ["CFBundleShortVersionString": "0.3"]
        #expect(AppInfo.versionString(from: info) == "0.3")
    }

    @Test func versionStringFallsBackToDevOutsideABundle() {
        #expect(AppInfo.versionString(from: nil) == "dev")
        #expect(AppInfo.versionString(from: [:]) == "dev")
    }

    @Test func menuTitleCombinesNameAndVersion() {
        let info: [String: Any] = ["CFBundleShortVersionString": "1.0"]
        #expect(AppInfo.menuTitle(from: info) == "Volume Split v1.0")
    }
}
