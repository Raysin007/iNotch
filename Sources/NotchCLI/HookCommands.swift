import Darwin
import Foundation
import NotchInstall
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
/// commit that was being pushed, and posts done or fail. With `--ci` and a
/// GitHub remote, the same activity then follows the GitHub Actions runs.
enum GitPushHook {
    typealias Ref = GitPush.Ref

    static func prePush(_ parsed: ParsedArguments) {
        guard let remote = parsed.positionals.first, let hookParent = parsed.options["git-pid"].flatMap(Int32.init) else { return }
        let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        let refs = GitPush.parseRefs(input)
        // The global hook runs the repository's own pre-push from its shell,
        // so when both carry the iNotch line this runs twice and the second
        // one's parent is that shell, not git. Find git itself, and let only
        // the first hook of each push post it.
        let gitPID = gitProcess(from: hookParent) ?? hookParent
        guard !refs.isEmpty, !GitPush.isDryRun(arguments(of: gitPID)) else { return }
        guard claim(push: gitPID) else {
            // Another hook already shows this push. If this one asks for CI,
            // leave a note for its waiter, which reads it once git exits.
            if parsed.has("ci") { try? "ci".write(toFile: claimPath(gitPID), atomically: true, encoding: .utf8) }
            return
        }

        let id = "git-" + ActivityLimits.randomID()
        let what = refs.count == 1 ? refs[0].shortName : "\(refs.count) refs"
        let title = "Pushing \(what) to \(remote)"
        guard let response = HookCommands.quietlySend(Request(
            command: .push, id: id, title: title, icon: "arrow.up.circle", source: "git"
        )), response.ok else {
            // The app may have taken the push and been too slow to answer.
            // Without a waiter nobody would finish it, so take it down.
            HookCommands.quietlySend(Request(command: .remove, id: id))
            release(push: gitPID)
            return
        }

        // Hand off to a detached copy of this tool. Its stdio goes to /dev/null
        // so git does not wait for it, and nobody waits for it to finish.
        var arguments = ["hook", "git-wait", "--git-pid", String(gitPID), "--id", id, "--remote", remote, "--title", what]
        if parsed.has("ci") { arguments.append("--ci") }
        arguments += refs.map { "\($0.remoteRef)=\($0.sha)" }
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
            release(push: gitPID)
        }
    }

    /// The detached waiter. Polls for git to exit, then reports the result.
    static func wait(_ parsed: ParsedArguments) {
        guard let gitPID = parsed.options["git-pid"].flatMap(Int32.init),
              let id = parsed.options["id"],
              let remote = parsed.options["remote"]
        else { return }
        defer { release(push: gitPID) }
        let what = parsed.options["title"] ?? "branch"
        let refs = parsed.positionals.compactMap { word -> Ref? in
            let parts = word.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            return Ref(remoteRef: String(parts[0]), sha: String(parts[1]))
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

        guard pushSucceeded(remote: remote, refs: refs) else {
            HookCommands.quietlySend(Request(
                command: .fail, id: id, title: "Push to \(remote) failed", subtitle: "\(what) was not updated"
            ))
            return
        }
        let pushed = "Pushed \(what) to \(remote)"
        let wantsCI = parsed.has("ci") || (try? String(contentsOfFile: claimPath(gitPID), encoding: .utf8))?.contains("ci") == true
        if wantsCI, followActions(id: id, remote: remote, refs: refs, what: what, pushed: pushed) {
            return
        }
        HookCommands.quietlySend(Request(command: .done, id: id, title: pushed))
    }

    /// Whether every branch moved on the remote. Only a named remote has
    /// tracking branches to check, and tags have none, so a push to a URL or
    /// of tags only counts as done once git exits.
    static func pushSucceeded(remote: String, refs: [Ref]) -> Bool {
        let named = !remote.contains("/") && !remote.contains(":")
        guard named else { return true }
        return refs.filter(\.isBranch).allSatisfy { ref in
            gitOutput(["rev-parse", "--verify", "--quiet", "refs/remotes/\(remote)/\(ref.shortName)"]) == ref.sha
        }
    }

    /// Keeps the activity running while GitHub Actions checks the push, then
    /// finishes it with the result. Returns false when there is nothing to
    /// follow (not GitHub, no gh, no runs), so the caller posts a plain done.
    static func followActions(id: String, remote: String, refs: [Ref], what: String, pushed: String) -> Bool {
        let remoteURL = remote.contains("/") || remote.contains(":") ? remote : gitOutput(["remote", "get-url", remote])
        guard let repository = remoteURL.flatMap(GitHubActions.repository(fromRemoteURL:)),
              let gh = GitHubCLI.find()
        else { return false }

        HookCommands.quietlySend(Request(command: .update, id: id, title: pushed, subtitle: "Waiting for GitHub Actions"))
        var commits: [String] = []
        for ref in refs where !commits.contains(ref.sha) { commits.append(ref.sha) }

        let last = GitHubActions.follow(
            repository: repository,
            commits: commits,
            branch: what,
            runner: { GitHubCLI.run(gh, $0) },
            post: { update in
                switch update.outcome {
                case .running:
                    HookCommands.quietlySend(Request(
                        command: .update, id: id, title: update.title, subtitle: update.subtitle,
                        progress: update.progress, icon: "checkmark.seal", url: update.url
                    ))
                case .passed:
                    HookCommands.quietlySend(Request(command: .done, id: id, title: update.title, subtitle: update.subtitle, url: update.url))
                case .failed:
                    HookCommands.quietlySend(Request(command: .fail, id: id, title: update.title, subtitle: update.subtitle, url: update.url))
                }
            }
        )
        switch last?.outcome {
        case .passed?, .failed?:
            return true
        case .running?:
            // Gave up after two hours. Say so rather than spin forever.
            HookCommands.quietlySend(Request(command: .done, id: id, title: pushed, subtitle: "Stopped following GitHub Actions"))
            return true
        case nil:
            return false
        }
    }

    /// Walks up from `pid` to the nearest process named git, a few levels
    /// at most.
    static func gitProcess(from pid: Int32) -> Int32? {
        var current = pid
        for _ in 0..<4 {
            guard current > 1 else { return nil }
            let name = run("/bin/ps", ["-o", "comm=", "-p", String(current)]).map { ($0 as NSString).lastPathComponent }
            if name == "git" { return current }
            guard let parent = run("/bin/ps", ["-o", "ppid=", "-p", String(current)]).flatMap({ Int32($0.trimmingCharacters(in: .whitespaces)) }) else { return nil }
            current = parent
        }
        return nil
    }

    /// A marker file per git process, created only if it does not exist yet
    /// (O_EXCL), so exactly one hook wins. One older than an hour is left
    /// from a waiter that never finished and is replaced.
    static func claim(push gitPID: Int32) -> Bool {
        let path = claimPath(gitPID)
        if let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) > 3600 {
            try? FileManager.default.removeItem(atPath: path)
        }
        let descriptor = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }

    static func release(push gitPID: Int32) {
        try? FileManager.default.removeItem(atPath: claimPath(gitPID))
    }

    static func claimPath(_ gitPID: Int32) -> String {
        (NSTemporaryDirectory() as NSString).appendingPathComponent("notch-git-push-\(gitPID)")
    }

    /// The command line of a running process, split into words. `ps` puts
    /// it on one line; arguments with spaces split oddly, which is fine for
    /// spotting a flag.
    static func arguments(of pid: Int32) -> [String] {
        run("/bin/ps", ["-o", "args=", "-p", String(pid)])?.split(separator: " ").map(String.init) ?? []
    }

    /// A git command in the current folder, which git set to the repository
    /// root before running the hook.
    static func gitOutput(_ arguments: [String]) -> String? {
        run("/usr/bin/env", ["git"] + arguments)
    }

    private static func run(_ executable: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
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
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
