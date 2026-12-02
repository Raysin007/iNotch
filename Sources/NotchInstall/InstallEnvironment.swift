import Foundation

/// Where the installers write and how the hooks they write call the tool.
/// Shared by the `notch` command and the app's settings window, so both
/// produce the same files. Tests point `home` at a scratch folder.
public struct InstallEnvironment {
    /// The user's home folder. `~/.zshrc`, `~/.claude` and the Notch
    /// support folder are found under it.
    public var home: String
    /// How a hook invokes the tool: `notch` when a shell will find it on
    /// PATH, otherwise the quoted absolute path of a copy that exists.
    public var command: String
    /// Extra variables for the git calls. Tests set `GIT_CONFIG_GLOBAL` so
    /// the real global config is never touched.
    public var gitEnvironment: [String: String]

    public init(home: String, command: String, gitEnvironment: [String: String] = [:]) {
        self.home = home
        self.command = command
        self.gitEnvironment = gitEnvironment
    }

    /// The real environment. `executable` is the copy of the tool to fall
    /// back on when none is on PATH: the CLI passes itself, the app passes
    /// the copy inside its bundle.
    public static func detect(executable: URL?) -> InstallEnvironment {
        let home = ProcessInfo.processInfo.environment["HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        return InstallEnvironment(home: home, command: CommandLocator.reference(fallback: executable))
    }

    public var supportFolder: String { "\(home)/Library/Application Support/Notch" }
    public var zshrc: String { "\(home)/.zshrc" }
    public var claudeSettings: String { "\(home)/.claude/settings.json" }
}

/// Decides how hooks should spell the tool.
public enum CommandLocator {
    /// Folders a terminal, git or Claude Code will search even when this
    /// process (a GUI app, say) was started with a short PATH.
    public static let usualFolders = ["/opt/homebrew/bin", "/usr/local/bin"]

    public static func reference(fallback: URL?) -> String {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let folders = path.split(separator: ":").map(String.init) + usualFolders
        if folders.contains(where: { FileManager.default.isExecutableFile(atPath: "\($0)/notch") }) {
            return "notch"
        }
        if let fallback, FileManager.default.isExecutableFile(atPath: fallback.path) {
            return shellQuoted(fallback.path)
        }
        return "notch"
    }

    /// True when `reference` names the tool rather than a path.
    public static func isBareName(_ command: String) -> Bool { command == "notch" }

    /// Single quotes survive every character a path can contain, apart from
    /// a single quote itself, which becomes `'\''`.
    public static func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// A failure while writing the user's files. Shown as is.
public struct InstallError: Error, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// What an install or remove did, one line each, for the CLI to print.
public struct InstallReport {
    public var lines: [String]
    public init(_ lines: [String]) { self.lines = lines }
}

enum Files {
    static func read(_ path: String) -> String? {
        try? String(contentsOfFile: path, encoding: .utf8)
    }

    static func write(_ text: String, to requested: String, executable: Bool = false) throws {
        // Write through a symlink (a dotfiles repo, say) instead of replacing
        // the link with a plain file, which an atomic write would do.
        let path = URL(fileURLWithPath: requested).resolvingSymlinksInPath().path
        let folder = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        do {
            try text.write(toFile: path, atomically: true, encoding: .utf8)
            if executable {
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
            }
        } catch {
            throw InstallError("could not write \(path): \(error.localizedDescription)")
        }
    }
}

/// Runs git and returns stdout, or nil when it exits non zero or cannot run.
enum Git {
    static func run(_ arguments: [String], environment extra: [String: String], directory: String? = nil) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git"] + arguments
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in extra { environment[key] = value }
        process.environment = environment
        if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory) }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
