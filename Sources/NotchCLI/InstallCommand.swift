import Foundation
import NotchProtocol

/// `notch install <shell|claude|git>` and `notch uninstall <...>`: the built in
/// sources. Each one is a small piece of configuration in the user's own
/// files, written once here so nobody has to copy snippets from the docs.
enum InstallCommand {
    static func execute(target: String, remove: Bool, parsed: ParsedArguments) throws -> Int32 {
        switch target {
        case "shell": try remove ? ShellHookInstaller.remove() : ShellHookInstaller.install()
        case "claude": try remove ? ClaudeHookInstaller.remove() : ClaudeHookInstaller.install(sound: parsed.has("sound"))
        case "git": try remove ? GitHookInstaller.remove() : GitHookInstaller.install(force: parsed.has("force"))
        default: throw UsageError("unknown install target '\(target)'; use shell, claude or git")
        }
        if !remove, !isOnPath() {
            warn("note: 'notch' is not on your PATH, so the hook will stay quiet until it is.")
            warn("      for example: ln -s \"\(executablePath)\" /usr/local/bin/notch")
        }
        return ExitCode.ok
    }

    /// Whether a shell would find `notch` by name.
    static func isOnPath() -> Bool {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return path.split(separator: ":").contains { folder in
            FileManager.default.isExecutableFile(atPath: "\(folder)/notch")
        }
    }

    static var executablePath: String {
        Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
    }

    /// $HOME first, so a test can point the installers at a scratch folder.
    static var home: String {
        if let home = ProcessInfo.processInfo.environment["HOME"], !home.isEmpty { return home }
        return FileManager.default.homeDirectoryForCurrentUser.path
    }
}

/// A failure while writing the user's files. Printed as "notch: <message>", exit 1.
struct InstallError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - zsh

/// Shows any command that runs longer than ten seconds. The snippet lives in
/// its own file under Application Support, so upgrades can rewrite it, and
/// one `source` line in ~/.zshrc loads it.
enum ShellHookInstaller {
    static let marker = "# iNotch"
    static var snippetURL: URL {
        let folder = URL(fileURLWithPath: "\(InstallCommand.home)/Library/Application Support/Notch", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("notch.zsh")
    }
    static var zshrc: String { "\(InstallCommand.home)/.zshrc" }

    static let snippet = """
    # iNotch shell hook. Shows a command in the notch once it has run for
    # NOTCH_MIN_SECONDS (default 10) and announces how it ended.
    # Written by `notch install shell`; `notch uninstall shell` removes it.
    _notch_preexec() {
      command -v notch >/dev/null 2>&1 || return 0
      _NOTCH_CMD="${1:0:60}"
      _NOTCH_ID="sh-$$-$RANDOM"
      # A detached waiter posts the activity only if the command is still
      # running after the delay. The subshell keeps job control quiet.
      _NOTCH_WAITER=$( ( sleep "${NOTCH_MIN_SECONDS:-10}"; notch push "$_NOTCH_CMD" --id "$_NOTCH_ID" --icon terminal --source shell ) >/dev/null 2>&1 & echo $! )
    }
    _notch_precmd() {
      local rc=$?
      [[ -n "$_NOTCH_WAITER" ]] || return 0
      if kill "$_NOTCH_WAITER" 2>/dev/null; then
        : # finished before the delay, so nothing was shown
      elif (( rc == 0 )); then
        notch done "$_NOTCH_CMD" --id "$_NOTCH_ID" >/dev/null 2>&1
      else
        notch fail "$_NOTCH_CMD" --id "$_NOTCH_ID" --subtitle "exit $rc" >/dev/null 2>&1
      fi
      unset _NOTCH_WAITER _NOTCH_CMD _NOTCH_ID
    }
    autoload -Uz add-zsh-hook
    add-zsh-hook preexec _notch_preexec
    add-zsh-hook precmd _notch_precmd

    """

    static var sourceLine: String {
        "[ -f \"$HOME/Library/Application Support/Notch/notch.zsh\" ] && source \"$HOME/Library/Application Support/Notch/notch.zsh\" \(marker)"
    }

    static func install() throws {
        do {
            try snippet.write(to: snippetURL, atomically: true, encoding: .utf8)
        } catch {
            throw InstallError("could not write \(snippetURL.path): \(error.localizedDescription)")
        }

        var contents = (try? String(contentsOfFile: zshrc, encoding: .utf8)) ?? ""
        if contents.contains(marker) {
            print(line: "updated \(snippetURL.path); ~/.zshrc already loads it")
        } else {
            if !contents.isEmpty, !contents.hasSuffix("\n") { contents += "\n" }
            contents += sourceLine + "\n"
            do {
                try contents.write(toFile: zshrc, atomically: true, encoding: .utf8)
            } catch {
                throw InstallError("could not write \(zshrc): \(error.localizedDescription)")
            }
            print(line: "wrote \(snippetURL.path) and added one line to ~/.zshrc")
        }
        print(line: "open a new terminal, or run: source ~/.zshrc")
        print(line: "commands longer than 10 seconds now show in the notch (set NOTCH_MIN_SECONDS to change)")
    }

    static func remove() throws {
        if let contents = try? String(contentsOfFile: zshrc, encoding: .utf8), contents.contains(marker) {
            let kept = contents.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.contains(marker) }
                .joined(separator: "\n")
            do {
                try kept.write(toFile: zshrc, atomically: true, encoding: .utf8)
            } catch {
                throw InstallError("could not write \(zshrc): \(error.localizedDescription)")
            }
        }
        try? FileManager.default.removeItem(at: snippetURL)
        print(line: "removed the iNotch line from ~/.zshrc and \(snippetURL.path)")
        print(line: "open a new terminal for the change to take effect")
    }
}

// MARK: - Claude Code

/// Adds `notch hook claude` to the hooks in ~/.claude/settings.json for the
/// events the hook understands. Other hooks in the file are left alone.
enum ClaudeHookInstaller {
    static let events = ["UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]
    static let commandPrefix = "notch hook claude"
    static var settingsPath: String { "\(InstallCommand.home)/.claude/settings.json" }

    static func install(sound: Bool) throws {
        var settings = try readSettings()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        let command = sound ? "\(commandPrefix) --sound" : commandPrefix

        var added = 0
        for event in events {
            var entries = hooks[event] as? [[String: Any]] ?? []
            // Replace an older iNotch entry rather than adding a second one.
            entries.removeAll(where: isOurs)
            entries.append(["hooks": [["type": "command", "command": command]]])
            hooks[event] = entries
            added += 1
        }
        settings["hooks"] = hooks
        try writeSettings(settings)
        print(line: "added \(command) to \(added) hook events in ~/.claude/settings.json")
        print(line: "new Claude Code sessions show as an activity: working, needs you, finished")
    }

    static func remove() throws {
        var settings = try readSettings()
        guard var hooks = settings["hooks"] as? [String: Any] else {
            print(line: "nothing to remove in ~/.claude/settings.json")
            return
        }
        for (event, value) in hooks {
            guard var entries = value as? [[String: Any]] else { continue }
            entries.removeAll(where: isOurs)
            hooks[event] = entries.isEmpty ? nil : entries
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try writeSettings(settings)
        print(line: "removed the iNotch hooks from ~/.claude/settings.json")
    }

    /// True for a hook group whose only command is ours.
    private static func isOurs(_ entry: [String: Any]) -> Bool {
        let commands = (entry["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String }
        return !commands.isEmpty && commands.allSatisfy { $0.hasPrefix(commandPrefix) }
    }

    private static func readSettings() throws -> [String: Any] {
        guard let data = FileManager.default.contents(atPath: settingsPath) else { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InstallError("\(settingsPath) is not a JSON object; fix it by hand, then try again")
        }
        return object
    }

    /// Writes the file back pretty printed, keeping a copy of the previous
    /// version next to it. JSONSerialization sorts the keys, so the order of
    /// existing settings may change; their values do not.
    private static func writeSettings(_ settings: [String: Any]) throws {
        let folder = (settingsPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: settingsPath) {
            let backup = settingsPath + ".bak"
            try? FileManager.default.removeItem(atPath: backup)
            try? FileManager.default.copyItem(atPath: settingsPath, toPath: backup)
        }
        do {
            let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: URL(fileURLWithPath: settingsPath), options: .atomic)
        } catch {
            throw InstallError("could not write \(settingsPath): \(error.localizedDescription)")
        }
    }
}

// MARK: - git

/// Writes a pre-push hook into the current repository.
enum GitHookInstaller {
    static let marker = "iNotch"
    static let script = """
    #!/bin/sh
    # iNotch: show the push in the notch and announce how it went.
    # Written by `notch install git`; `notch uninstall git` removes it.
    command -v notch >/dev/null 2>&1 || exit 0
    notch hook git-pre-push --git-pid "$PPID" "$@" 2>/dev/null || true
    exit 0

    """

    static func install(force: Bool) throws {
        let path = try hookPath()
        if let existing = try? String(contentsOfFile: path, encoding: .utf8), !existing.contains(marker) {
            guard force else {
                throw InstallError("""
                    \(path) already exists.
                    Add these two lines to it, or run again with --force to replace it:
                      command -v notch >/dev/null 2>&1 || exit 0
                      notch hook git-pre-push --git-pid "$PPID" "$@" 2>/dev/null || true
                    """)
            }
        }
        do {
            try script.write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        } catch {
            throw InstallError("could not write \(path): \(error.localizedDescription)")
        }
        print(line: "wrote \(path)")
        print(line: "git push in this repository now shows in the notch")
    }

    static func remove() throws {
        let path = try hookPath()
        guard let existing = try? String(contentsOfFile: path, encoding: .utf8) else {
            print(line: "no pre-push hook to remove")
            return
        }
        guard existing.contains(marker) else {
            throw InstallError("\(path) was not written by notch; leaving it alone")
        }
        try? FileManager.default.removeItem(atPath: path)
        print(line: "removed \(path)")
    }

    /// Asks git where this repository keeps its hooks, so worktrees and a
    /// custom core.hooksPath both work.
    static func hookPath() throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "rev-parse", "--git-path", "hooks"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw InstallError("could not run git: \(error.localizedDescription)")
        }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        guard process.terminationStatus == 0, !output.isEmpty else {
            throw InstallError("not inside a git repository; cd into one and run this again")
        }
        let folder = output.hasPrefix("/") ? output : FileManager.default.currentDirectoryPath + "/" + output
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return folder + "/pre-push"
    }
}
