import Darwin
import Foundation

/// An application as the user knows it: all the processes that play sound on its behalf.
public struct AppGroup: Equatable, Sendable {
    /// Path of the application bundle, for example "/Applications/Google Chrome.app".
    public let path: String
    /// Name shown to the user, for example "Google Chrome".
    public let name: String
    /// Every audio process that belongs to this application.
    public let processIDs: [pid_t]
    /// The Core Audio object of each of those processes, in the same order.
    public let objectIDs: [UInt32]

    public init(path: String, name: String, processIDs: [pid_t], objectIDs: [UInt32] = []) {
        self.path = path
        self.name = name
        self.processIDs = processIDs
        self.objectIDs = objectIDs
    }
}

/// Reads process information from the system.
public enum SystemProcessInfo {
    /// Executable path of a process, or nil if it cannot be read.
    public static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// Parent process of a process, or nil if it cannot be read.
    public static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    /// Display name of an application bundle, without the ".app" extension.
    public static func displayName(ofAppAt path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

/// Turns raw audio processes into the applications a user recognises.
///
/// Browsers and other apps play sound from helper processes buried inside their bundle,
/// and command line tools such as `say` have no bundle at all. Both cases are resolved
/// by finding the outermost ".app" in the process path, then in its parents.
public enum AppGrouper {
    /// Deepest processes are followed at most this far up the parent chain.
    private static let maxParentDepth = 16

    /// Returns the outermost application bundle of a path, or nil if there is none.
    /// "/Applications/Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
    /// gives "/Applications/Chrome.app".
    public static func outermostAppPath(in path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    /// Finds the application a process belongs to: its own bundle first,
    /// then the bundle of the closest ancestor that has one.
    public static func appPath(
        for pid: pid_t,
        processPath: (pid_t) -> String? = SystemProcessInfo.path(of:),
        parent: (pid_t) -> pid_t? = SystemProcessInfo.parent(of:)
    ) -> String? {
        var current = pid
        for _ in 0..<maxParentDepth {
            guard current > 1 else { return nil }
            if let path = processPath(current), let app = outermostAppPath(in: path) {
                return app
            }
            guard let next = parent(current), next != current else { return nil }
            current = next
        }
        return nil
    }

    /// Path of this application's own bundle, or nil when running outside an app (tests, `swift run`).
    public static var ownAppPath: String? {
        let path = Bundle.main.bundlePath
        return path.hasSuffix(".app") ? path : nil
    }

    /// True for executables that belong to the operating system itself (daemons, helpers).
    public static func isSystemPath(_ path: String) -> Bool {
        let prefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]
        return prefixes.contains { path.hasPrefix($0) }
    }

    /// Groups audio processes by application, sorted by name.
    ///
    /// A process with no application in its ancestry (a command line tool started by a
    /// background service, for example) is listed under its own executable name, unless it
    /// is part of the operating system. The process `excluding` (the app itself) is left out.
    public static func groups(
        for processes: [AudioProcess],
        excluding ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
        excludingAppPath ownApp: String? = AppGrouper.ownAppPath,
        processPath: (pid_t) -> String? = SystemProcessInfo.path(of:),
        parent: (pid_t) -> pid_t? = SystemProcessInfo.parent(of:),
        displayName: (String) -> String = SystemProcessInfo.displayName(ofAppAt:)
    ) -> [AppGroup] {
        var processesByPath: [String: [AudioProcess]] = [:]
        var namesByPath: [String: String] = [:]

        for process in processes where process.pid != ownPID {
            if let app = appPath(for: process.pid, processPath: processPath, parent: parent) {
                processesByPath[app, default: []].append(process)
                namesByPath[app] = displayName(app)
            } else if let executable = processPath(process.pid), !isSystemPath(executable) {
                processesByPath[executable, default: []].append(process)
                namesByPath[executable] = (executable as NSString).lastPathComponent
            }
        }

        // This app never lists or captures itself, nor another running copy of itself:
        // capturing the sound that another copy plays back would mute it.
        if let ownApp { processesByPath.removeValue(forKey: ownApp) }

        return processesByPath
            .map { path, members in
                let sorted = members.sorted { $0.pid < $1.pid }
                return AppGroup(
                    path: path,
                    name: namesByPath[path] ?? path,
                    processIDs: sorted.map(\.pid),
                    objectIDs: sorted.map(\.objectID)
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
