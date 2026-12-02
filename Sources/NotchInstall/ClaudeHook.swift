import Foundation

/// Adds `notch hook claude` to the hooks in ~/.claude/settings.json for the
/// events the hook understands. Other hooks in the file are left alone.
public enum ClaudeHookInstaller {
    public static let events = ["UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]
    /// Every command the installer ever wrote contains this.
    static let signature = " hook claude"

    public struct Status: Equatable {
        public var installed: Bool
        public var sound: Bool
    }

    public static func status(_ env: InstallEnvironment) -> Status {
        let text = Files.read(env.claudeSettings) ?? ""
        return Status(installed: text.contains(signature), sound: text.contains(signature + " --sound"))
    }

    static func command(_ env: InstallEnvironment, sound: Bool) -> String {
        env.command + signature + (sound ? " --sound" : "")
    }

    @discardableResult
    public static func install(_ env: InstallEnvironment, sound: Bool) throws -> InstallReport {
        var settings = try readSettings(env)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        let command = command(env, sound: sound)

        for event in events {
            var entries = hooks[event] as? [[String: Any]] ?? []
            // Replace an older iNotch entry rather than adding a second one.
            entries.removeAll(where: isOurs)
            entries.append(["hooks": [["type": "command", "command": command]]])
            hooks[event] = entries
        }
        settings["hooks"] = hooks
        try writeSettings(settings, env)
        return InstallReport([
            "added \(command) to \(events.count) hook events in ~/.claude/settings.json",
            "new Claude Code sessions show as an activity: working, needs you, finished",
        ])
    }

    @discardableResult
    public static func remove(_ env: InstallEnvironment) throws -> InstallReport {
        var settings = try readSettings(env)
        guard var hooks = settings["hooks"] as? [String: Any] else {
            return InstallReport(["nothing to remove in ~/.claude/settings.json"])
        }
        for (event, value) in hooks {
            guard var entries = value as? [[String: Any]] else { continue }
            entries.removeAll(where: isOurs)
            hooks[event] = entries.isEmpty ? nil : entries
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try writeSettings(settings, env)
        return InstallReport(["removed the iNotch hooks from ~/.claude/settings.json"])
    }

    /// True for a hook group whose only command is ours.
    private static func isOurs(_ entry: [String: Any]) -> Bool {
        let commands = (entry["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String }
        return !commands.isEmpty && commands.allSatisfy { $0.contains(signature) }
    }

    private static func readSettings(_ env: InstallEnvironment) throws -> [String: Any] {
        guard let data = FileManager.default.contents(atPath: env.claudeSettings) else { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InstallError("\(env.claudeSettings) is not a JSON object; fix it by hand, then try again")
        }
        return object
    }

    /// Writes the file back pretty printed, keeping a copy of the previous
    /// version next to it. JSONSerialization sorts the keys, so the order of
    /// existing settings may change; their values do not.
    private static func writeSettings(_ settings: [String: Any], _ env: InstallEnvironment) throws {
        let path = env.claudeSettings
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: path) {
            let backup = path + ".bak"
            try? FileManager.default.removeItem(atPath: backup)
            try? FileManager.default.copyItem(atPath: path, toPath: backup)
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            throw InstallError("could not write \(path): \(error.localizedDescription)")
        }
    }
}
