import Foundation

/// Static information about the application, shown in the menu.
public enum AppInfo {
    /// Name displayed to the user.
    public static let displayName = "Volume Split"

    /// Returns the version string read from an Info.plist dictionary,
    /// or "dev" when the app runs outside a bundle (for example with `swift run`).
    public static func versionString(from info: [String: Any]?) -> String {
        info?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    /// Title of the first, non-clickable menu entry, for example "Volume Split v0.1".
    public static func menuTitle(from info: [String: Any]?) -> String {
        "\(displayName) v\(versionString(from: info))"
    }
}
