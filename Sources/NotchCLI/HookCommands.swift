import Darwin
import Foundation
import NotchProtocol

/// `notch hook <kind>`: the commands other tools call, not people.
///
/// Claude Code and git run these with details on stdin. They have two rules
/// the ordinary commands do not: print nothing on stdout (Claude Code feeds a
/// hook's stdout back into the conversation) and exit 0 whatever happens, so
/// a closed notch app never breaks a push or a chat.
enum HookCommands {
    static func execute(_ arguments: [String]) -> Int32 {
        guard let kind = arguments.first else {
            warn("hook needs a kind: claude, git-pre-push")
            return ExitCode.usage
        }
        let parsed: ParsedArguments
        do {
            parsed = try ParsedArguments(Array(arguments.dropFirst()))
        } catch let error as UsageError {
            warn(error.message)
            return ExitCode.usage
        } catch {
            return ExitCode.usage
        }

        switch kind {
        case "claude": ClaudeHook.run(parsed)
        case "git-pre-push": GitPushHook.prePush(parsed)
        case "git-wait": GitPushHook.wait(parsed)
        default: warn("unknown hook '\(kind)'")
        }
        return ExitCode.ok
    }

    /// Everything on stdin, as a JSON object. Nil when it is not one.
    static func readJSONInput() -> [String: Any]? {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard !data.isEmpty else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Sends a request and swallows every error. Hooks report nothing.
    @discardableResult
    static func quietlySend(_ request: Request) -> Response? {
        try? NotchClient().send(request)
    }

    /// Keeps only the characters an activity id may contain.
    static func idSafe(_ text: String) -> String {
        String(text.unicodeScalars.filter { ActivityLimits.idCharacters.contains($0) })
    }
}

// MARK: - Claude Code

/// One activity per Claude Code session: running while Claude works, waiting
/// when it needs a permission or an answer, done when it stops.
///
/// Reads the hook event Claude Code puts on stdin. Field names follow the
/// hooks reference: https://code.claude.com/docs/en/hooks
enum ClaudeHook {
    static let title = "Claude is working"

    static func run(_ parsed: ParsedArguments) {
        guard let input = HookCommands.readJSONInput(),
              let event = input["hook_event_name"] as? String
        else { return }

        let sound = parsed.has("sound") ? true : nil
        let session = (input["session_id"] as? String).map(HookCommands.idSafe) ?? ""
        let id = session.isEmpty ? "claude" : "claude-" + String(session.prefix(8))
        let project = (input["cwd"] as? String).map { ($0 as NSString).lastPathComponent }
        let url = (input["cwd"] as? String)

        switch event {
        case "UserPromptSubmit":
            HookCommands.quietlySend(Request(
                command: .push, id: id, title: title, subtitle: project, icon: "sparkles", source: "claude", url: url
            ))

        case "PreToolUse":
            let detail = toolDescription(input)
            // The session may have started before the hook was installed, so
            // fall back to creating the activity when there is none to update.
            let response = HookCommands.quietlySend(Request(command: .update, id: id, subtitle: detail))
            if let response, !response.ok {
                HookCommands.quietlySend(Request(
                    command: .push, id: id, title: title, subtitle: detail, icon: "sparkles", source: "claude", url: url
                ))
            }

        case "Notification":
            let type = input["notification_type"] as? String ?? ""
            let message = input["message"] as? String
            switch type {
            case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
                HookCommands.quietlySend(Request(
                    command: .wait, id: id, title: "Claude needs you", subtitle: message ?? project,
                    source: "claude", sound: sound, url: url
                ))
            default:
                // idle_prompt arrives a minute after Stop already said done;
                // auth and quota notices are not about this session's work.
                break
            }

        case "Stop":
            HookCommands.quietlySend(Request(
                command: .done, id: id, title: "Claude finished", subtitle: project, source: "claude", sound: sound, url: url
            ))

        case "SessionEnd":
            HookCommands.quietlySend(Request(command: .remove, id: id))

        default:
            break
        }
    }

    /// A short line for the subtitle: the command for Bash, the file for the
    /// editing tools, otherwise the tool's name.
    static func toolDescription(_ input: [String: Any]) -> String {
        let tool = input["tool_name"] as? String ?? "a tool"
        let toolInput = input["tool_input"] as? [String: Any] ?? [:]
        let limit = 80
        switch tool {
        case "Bash":
            if let command = toolInput["command"] as? String {
                let oneLine = command.split(whereSeparator: \.isNewline).first.map(String.init) ?? command
                return String(oneLine.prefix(limit))
            }
        case "Edit", "Write", "Read", "MultiEdit", "NotebookEdit":
            if let path = toolInput["file_path"] as? String {
                return "\(tool) \((path as NSString).lastPathComponent)"
            }
        case "Grep", "Glob":
            if let pattern = toolInput["pattern"] as? String {
                return "\(tool) \(String(pattern.prefix(limit)))"
            }
        default:
            break
        }
        return "Running \(tool)"
    }
}

// MARK: - git push

/// A pre-push hook cannot see the push finish, so the hook posts the running
/// activity and leaves behind a small waiter process. The waiter watches for
/// git to exit, then checks whether the remote tracking branch moved to the
/// commit that was being pushed, and posts done or fail.
enum GitPushHook {
    struct Ref {
        var branch: String
        var sha: String
    }

    static func prePush(_ parsed: ParsedArguments) {
        // git calls the hook as `pre-push <remote name> <remote url>` and
        // lists the refs on stdin, one per line:
        //   <local ref> <local sha> <remote ref> <remote sha>
        guard let remote = parsed.positionals.first, let gitPID = parsed.options["git-pid"].flatMap(Int32.init) else { return }
        let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        let refs = input.split(whereSeparator: \.isNewline).compactMap { line -> Ref? in
            let parts = line.split(separator: " ")
            guard parts.count == 4 else { return nil }
            // A sha of all zeros means the branch is being deleted.
            guard parts[1].contains(where: { $0 != "0" }) else { return nil }
            let branch = parts[2].hasPrefix("refs/heads/") ? String(parts[2].dropFirst("refs/heads/".count)) : String(parts[2])
            return Ref(branch: branch, sha: String(parts[1]))
        }
        guard !refs.isEmpty else { return }

        let id = "git-" + ActivityLimits.randomID()
        let what = refs.count == 1 ? refs[0].branch : "\(refs.count) branches"
        let title = "Pushing \(what) to \(remote)"
        guard let response = HookCommands.quietlySend(Request(
            command: .push, id: id, title: title, icon: "arrow.up.circle", source: "git"
        )), response.ok else { return }

        // Hand off to a detached copy of this tool. Its stdio goes to /dev/null
        // so git does not wait for it, and nobody waits for it to finish.
        var arguments = ["hook", "git-wait", "--git-pid", String(gitPID), "--id", id, "--remote", remote, "--title", what]
        arguments += refs.map { "\($0.branch)=\($0.sha)" }
        let process = Process()
        process.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            // No waiter means no result, so do not leave a running pill behind.
            HookCommands.quietlySend(Request(command: .remove, id: id))
        }
    }

    /// The detached waiter. Polls for git to exit, then reports the result.
    static func wait(_ parsed: ParsedArguments) {
        guard let gitPID = parsed.options["git-pid"].flatMap(Int32.init),
              let id = parsed.options["id"],
              let remote = parsed.options["remote"]
        else { return }
        let what = parsed.options["title"] ?? "branch"
        let refs = parsed.positionals.compactMap { word -> Ref? in
            let parts = word.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            return Ref(branch: String(parts[0]), sha: String(parts[1]))
        }

        // `kill` with signal 0 sends nothing; it only asks whether the process
        // exists. Give up after fifteen minutes so a stuck push does not leave
        // a waiter forever.
        let deadline = Date().addingTimeInterval(15 * 60)
        while kill(gitPID, 0) == 0, Date() < deadline {
            usleep(300_000)
        }
        if Date() >= deadline {
            HookCommands.quietlySend(Request(command: .remove, id: id))
            return
        }

        // Pushing to a URL rather than a named remote leaves no tracking
        // branch to check, so only a named remote can be verified.
        let verifiable = !remote.contains("/") && !remote.contains(":")
        let allMoved = verifiable && refs.allSatisfy { ref in
            remoteSHA(remote: remote, branch: ref.branch) == ref.sha
        }
        if !verifiable || allMoved {
            HookCommands.quietlySend(Request(command: .done, id: id, title: "Pushed \(what) to \(remote)"))
        } else {
            HookCommands.quietlySend(Request(
                command: .fail, id: id, title: "Push to \(remote) failed", subtitle: "\(what) was not updated"
            ))
        }
    }

    /// `git rev-parse refs/remotes/<remote>/<branch>` in the current folder,
    /// which git set to the repository root before running the hook.
    static func remoteSHA(remote: String, branch: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "rev-parse", "--verify", "--quiet", "refs/remotes/\(remote)/\(branch)"]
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
