import Darwin
import Foundation

/// A plain text report that a user can paste into a bug report.
/// It contains no file contents and no application data, only versions, the audio setup,
/// the names of the applications that are playing or adjusted, and the end of the log.
public enum Diagnostics {
    /// Builds the report from the current state of the machine.
    public static func makeReport(appVersion: String, adjustedLines: [String], playingApps: [String]) -> String {
        var system = utsname()
        uname(&system)
        let architecture = withUnsafePointer(to: &system.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(_SYS_NAMELEN)) { String(cString: $0) }
        }

        return format(
            header: [
                ("Volume Split", appVersion),
                ("macOS", ProcessInfo.processInfo.operatingSystemVersionString),
                ("Architecture", architecture),
                ("Output device", HAL.defaultOutputDeviceName() ?? "unknown"),
                ("Output device UID", HAL.defaultOutputDeviceUID() ?? "unknown"),
                ("Audio permission", "\(AudioPermission.current()) (raw \(AudioPermission.rawValue().map(String.init) ?? "n/a"))"),
            ],
            sections: [
                (title: "Playing now", lines: playingApps),
                (title: "Adjusted applications", lines: adjustedLines),
                (title: "Log (last lines)", lines: AppLog.tail(lines: 40)),
            ]
        )
    }

    /// Lays out the report. A section without lines reads "none".
    static func format(header: [(String, String)], sections: [(title: String, lines: [String])]) -> String {
        var output = header.map { "\($0.0): \($0.1)" }
        for section in sections {
            output.append("")
            output.append("== \(section.title) ==")
            output.append(contentsOf: section.lines.isEmpty ? ["none"] : section.lines)
        }
        return output.joined(separator: "\n") + "\n"
    }
}
