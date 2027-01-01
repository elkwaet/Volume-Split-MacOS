import Foundation

/// Minimal file log, kept in ~/Library/Logs/VolumeSplit/volume-split.log.
/// It helps to understand what happened on a machine we cannot look at.
public enum AppLog {
    /// When true, every line is also printed on the standard output.
    public static var echoToStandardOutput = false

    /// The file is emptied once it grows past this size.
    private static let maxBytes = 1_000_000
    private static let queue = DispatchQueue(label: "volume-split.log")

    public static let fileURL: URL = {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return library.appendingPathComponent("Logs/VolumeSplit/volume-split.log")
    }()

    /// The last lines of the log file, oldest first.
    public static func tail(lines count: Int) -> [String] {
        queue.sync {
            guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
            return Array(text.split(separator: "\n", omittingEmptySubsequences: true).suffix(count).map(String.init))
        }
    }

    public static func info(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        if echoToStandardOutput { print(message) }
        queue.sync {
            let manager = FileManager.default
            try? manager.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            if let size = (try? manager.attributesOfItem(atPath: fileURL.path))?[.size] as? Int, size > maxBytes {
                try? manager.removeItem(at: fileURL)
            }
            if !manager.fileExists(atPath: fileURL.path) {
                manager.createFile(atPath: fileURL.path, contents: nil)
            }
            guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        }
    }
}
