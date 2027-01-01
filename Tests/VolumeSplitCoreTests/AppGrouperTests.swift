import Foundation
import Testing
@testable import VolumeSplitCore

@Suite struct AppGrouperTests {
    private let chrome = "/Applications/Google Chrome.app"
    private let chromeHelper =
        "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework"
        + "/Versions/1/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"

    // MARK: outermostAppPath

    @Test func outermostAppPathReturnsTheOuterBundleOfAHelper() {
        #expect(AppGrouper.outermostAppPath(in: chromeHelper) == chrome)
    }

    @Test func outermostAppPathHandlesAPlainApp() {
        #expect(
            AppGrouper.outermostAppPath(in: "/Applications/VLC.app/Contents/MacOS/VLC")
                == "/Applications/VLC.app"
        )
    }

    @Test func outermostAppPathIgnoresPathsWithoutABundle() {
        #expect(AppGrouper.outermostAppPath(in: "/usr/bin/say") == nil)
        #expect(AppGrouper.outermostAppPath(in: "/opt/tools/my.application/bin/tool") == nil)
    }

    // MARK: appPath (parent chain)

    @Test func appPathUsesTheProcessOwnBundleFirst() {
        let paths: [pid_t: String] = [10: chromeHelper]
        let app = AppGrouper.appPath(for: 10, processPath: { paths[$0] }, parent: { _ in nil })
        #expect(app == chrome)
    }

    @Test func appPathWalksUpToTheTerminalForACommandLineTool() {
        // say -> zsh -> iTerm2
        let paths: [pid_t: String] = [
            300: "/usr/bin/say",
            200: "/bin/zsh",
            100: "/Applications/iTerm.app/Contents/MacOS/iTerm2",
        ]
        let parents: [pid_t: pid_t] = [300: 200, 200: 100, 100: 1]
        let app = AppGrouper.appPath(for: 300, processPath: { paths[$0] }, parent: { parents[$0] })
        #expect(app == "/Applications/iTerm.app")
    }

    @Test func appPathGivesUpOnDaemonsWithoutAnApplicationAncestor() {
        let paths: [pid_t: String] = [50: "/usr/sbin/coreaudiod"]
        let parents: [pid_t: pid_t] = [50: 1]
        let app = AppGrouper.appPath(for: 50, processPath: { paths[$0] }, parent: { parents[$0] })
        #expect(app == nil)
    }

    @Test func appPathStopsOnAParentLoop() {
        let app = AppGrouper.appPath(for: 7, processPath: { _ in "/usr/bin/tool" }, parent: { $0 == 7 ? 8 : 7 })
        #expect(app == nil)
    }

    // MARK: groups

    @Test func isSystemPathRecognisesOperatingSystemExecutables() {
        #expect(AppGrouper.isSystemPath("/usr/sbin/coreaudiod"))
        #expect(AppGrouper.isSystemPath("/System/Library/CoreServices/Siri.app/Contents/MacOS/Siri"))
        #expect(!AppGrouper.isSystemPath("/usr/bin/say"))
        #expect(!AppGrouper.isSystemPath("/opt/homebrew/bin/mpv"))
    }

    @Test func groupsListsAToolWithoutAnAppAncestorUnderItsOwnName() {
        let paths: [pid_t: String] = [40: "/usr/bin/say", 41: "/usr/libexec/corespeechd"]
        let processes = [40, 41].map { AudioProcess(objectID: UInt32($0), pid: $0, bundleID: nil) }

        let groups = AppGrouper.groups(for: processes, excluding: 0, processPath: { paths[$0] }, parent: { _ in 1 })

        #expect(groups.map(\.name) == ["say"])
        #expect(groups[0].path == "/usr/bin/say")
    }

    @Test func groupsMergesHelpersExcludesSelfAndDaemonsAndSortsByName() {
        let paths: [pid_t: String] = [
            11: chromeHelper,
            12: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
            21: "/Applications/VLC.app/Contents/MacOS/VLC",
            31: "/usr/sbin/coreaudiod",
            99: "/Applications/Volume Split.app/Contents/MacOS/VolumeSplit",
        ]
        let processes = paths.keys.sorted().map { AudioProcess(objectID: UInt32($0), pid: $0, bundleID: nil) }

        let groups = AppGrouper.groups(
            for: processes,
            excluding: 99,
            processPath: { paths[$0] },
            parent: { _ in 1 },
            displayName: { ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") }
        )

        #expect(groups.map(\.name) == ["Google Chrome", "VLC"])
        #expect(groups[0].processIDs == [11, 12])
        #expect(groups[0].objectIDs == [11, 12])
        #expect(groups[0].path == chrome)
    }
}
