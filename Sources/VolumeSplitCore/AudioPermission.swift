import Darwin
import Foundation

/// State of the "System Audio Recording" permission of this app.
///
/// Without it macOS still lets a tap be created, but the tap only delivers silence. Since a
/// tap also mutes the application it captures, a missing permission would silence the
/// application completely. The app therefore checks the permission before it captures anything.
public enum AudioPermission: Equatable, Sendable {
    case authorized
    case denied
    case notDetermined
    /// The state could not be read on this system: the app then behaves as if it were authorized.
    case unknown

    /// Where the user grants the permission in System Settings.
    public static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
    )!

    private typealias PreflightFunction = @convention(c) (CFString, CFDictionary?) -> Int

    /// macOS has no public call to read this permission. The private `TCCAccessPreflight`
    /// function is looked up at run time, and its absence is handled.
    private static let preflight: PreflightFunction? = {
        let path = "/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC"
        guard let handle = dlopen(path, RTLD_NOW), let symbol = dlsym(handle, "TCCAccessPreflight") else {
            return nil
        }
        return unsafeBitCast(symbol, to: PreflightFunction.self)
    }()

    public static func current() -> AudioPermission {
        guard let raw = rawValue() else { return .unknown }
        return interpret(raw)
    }

    /// The value returned by the system, for the diagnostics. Nil if it cannot be read.
    public static func rawValue() -> Int? {
        preflight?("kTCCServiceAudioCapture" as CFString, nil)
    }

    /// Maps the value returned by `TCCAccessPreflight`: 0 granted, 1 denied, anything else undecided.
    static func interpret(_ value: Int) -> AudioPermission {
        switch value {
        case 0: return .authorized
        case 1: return .denied
        default: return .notDetermined
        }
    }
}
