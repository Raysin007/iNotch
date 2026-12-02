import Foundation

/// Where the app listens and the CLI connects.
public enum SocketPath {
    /// Environment variable that overrides the socket location, for tests and
    /// for running two copies side by side.
    public static let environmentKey = "NOTCH_SOCKET"

    /// The socket lives in the user's Application Support folder, so each
    /// user on the Mac gets their own and the path survives reboots.
    /// Unix socket paths are limited to about 100 bytes, which a home
    /// directory path fits comfortably.
    public static var `default`: String {
        if let override = ProcessInfo.processInfo.environment[environmentKey], !override.isEmpty {
            return override
        }
        return supportDirectory().appendingPathComponent("notch.sock").path
    }

    /// `~/Library/Application Support/Notch`. Created on first use.
    public static func supportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let directory = base.appendingPathComponent("Notch", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
