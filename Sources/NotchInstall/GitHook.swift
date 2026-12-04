import Foundation

/// Shows `git push` in the notch. Two shapes:
///
/// - One repository: a `pre-push` file in that repository's hooks folder.
///   What `notch install git` writes.
/// - Every repository: git's global `core.hooksPath` pointed at a folder of
///   ours. git then runs hooks only from that folder, so it holds a small
///   delegate for every hook name that hands over to the repository's own
///   hook, and a `pre-push` that shows the push first. A repository that sets
///   its own `core.hooksPath` (husky and friends do) is unaffected, because
///   local config wins over global. What the settings window switches on.
///
/// Reference: https://git-scm.com/docs/githooks
public enum GitHookInstaller {
    public static let marker = "iNotch"
    /// In the hook line when the push should be followed into GitHub Actions.
    public static let ciFlag = "--ci"

    /// Every hook git may call on the client or server side, so none is
    /// lost when the global folder takes over.
    public static let hookNames = [
        "applypatch-msg", "pre-applypatch", "post-applypatch", "pre-commit", "pre-merge-commit",
        "prepare-commit-msg", "commit-msg", "post-commit", "pre-rebase", "post-checkout", "post-merge",
        "pre-push", "pre-receive", "update", "proc-receive", "post-receive", "post-update",
        "reference-transaction", "push-to-checkout", "pre-auto-gc", "post-rewrite", "sendemail-validate",
        "fsmonitor-watchman", "p4-changelist", "p4-prepare-changelist", "p4-post-changelist", "p4-pre-submit",
        "post-index-change",
    ]

    // MARK: - Scripts

    /// The pre-push body shared by both shapes. `chain` is what to do after
    /// the push is posted: nothing for a repository hook, hand over to the
    /// repository's own hook for the global one. `ci` adds `--ci`, which
    /// makes the waiter follow the GitHub Actions runs after the push.
    static func prePushScript(_ env: InstallEnvironment, chain: Bool, ci: Bool = false) -> String {
        var script = """
        #!/bin/sh
        # iNotch: show the push in the notch and announce how it went.
        # Written by iNotch Settings or `notch install git`.
        NOTCH=\(env.command)
        input=""
        if [ ! -t 0 ]; then input="$(cat)"; fi
        if command -v "$NOTCH" >/dev/null 2>&1; then
          printf '%s\\n' "$input" | "$NOTCH" hook git-pre-push --git-pid "$PPID"\(ci ? " \(ciFlag)" : "") "$@" 2>/dev/null || true
        fi

        """
        if chain {
            script += """
            # git runs hooks only from core.hooksPath, so run the repository's own
            # pre-push hook too, with the same input.
            local_hook="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/hooks/pre-push"
            if [ -x "$local_hook" ]; then
              if [ -n "$input" ]; then
                printf '%s\\n' "$input" | "$local_hook" "$@"
              else
                "$local_hook" "$@" </dev/null
              fi
              exit $?
            fi

            """
        }
        script += "exit 0\n"
        return script
    }

    /// A delegate for every other hook name: run the repository's own hook
    /// of the same name, if it has one, with the same input and arguments.
    static let delegateScript = """
    #!/bin/sh
    # iNotch global git hook. git runs hooks only from core.hooksPath, so this
    # hands over to the repository's own hook of the same name, if any.
    # Written by iNotch Settings or `notch install git --global`.
    local_hook="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/hooks/$(basename "$0")"
    if [ -x "$local_hook" ]; then exec "$local_hook" "$@"; fi
    exit 0

    """

    // MARK: - One repository

    /// Where this repository keeps its own hooks, the same folder for every
    /// worktree.
    public static func repositoryHookPath(_ env: InstallEnvironment, directory: String? = nil) throws -> String {
        // The repository's own hooks folder. Not `--git-path hooks`: that
        // follows core.hooksPath, which points at the global folder once the
        // every-repository switch is on. The common dir is shared by worktrees.
        guard let common = Git.run(["rev-parse", "--path-format=absolute", "--git-common-dir"], environment: env.gitEnvironment, directory: directory),
              !common.isEmpty
        else {
            throw InstallError("not inside a git repository; cd into one and run this again")
        }
        let folder = common + "/hooks"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        return folder + "/pre-push"
    }

    @discardableResult
    public static func installRepository(_ env: InstallEnvironment, force: Bool, ci: Bool = false, directory: String? = nil) throws -> InstallReport {
        let path = try repositoryHookPath(env, directory: directory)
        if let existing = Files.read(path), !existing.contains(marker), !force {
            throw InstallError("""
                \(path) already exists.
                Add these lines to it, or run again with --force to replace it:
                  NOTCH=\(env.command)
                  command -v "$NOTCH" >/dev/null 2>&1 && "$NOTCH" hook git-pre-push --git-pid "$PPID" "$@" 2>/dev/null || true
                """)
        }
        try Files.write(prePushScript(env, chain: false, ci: ci), to: path, executable: true)
        var lines = ["wrote \(path)", "git push in this repository now shows in the notch"]
        if ci { lines.append(ciNote(env)) }
        return InstallReport(lines)
    }

    @discardableResult
    public static func removeRepository(_ env: InstallEnvironment, directory: String? = nil) throws -> InstallReport {
        let path = try repositoryHookPath(env, directory: directory)
        guard let existing = Files.read(path) else {
            return InstallReport(["no pre-push hook to remove"])
        }
        guard existing.contains(marker) else {
            throw InstallError("\(path) was not written by notch; leaving it alone")
        }
        try? FileManager.default.removeItem(atPath: path)
        return InstallReport(["removed \(path)"])
    }

    // MARK: - Every repository

    public static func globalFolder(_ env: InstallEnvironment) -> String { "\(env.supportFolder)/git-hooks" }

    public enum GlobalStatus: Equatable {
        case installed
        case notInstalled
        /// Someone else owns the global hooks path. The toggle is disabled
        /// and the path shown, so the user can decide.
        case otherHooksPath(String)
    }

    public static func globalStatus(_ env: InstallEnvironment) -> GlobalStatus {
        guard let current = Git.run(["config", "--global", "--get", "core.hooksPath"], environment: env.gitEnvironment),
              !current.isEmpty
        else { return .notInstalled }
        let expanded = (current as NSString).expandingTildeInPath
        return expanded == globalFolder(env) ? .installed : .otherHooksPath(current)
    }

    @discardableResult
    public static func installGlobal(_ env: InstallEnvironment, ci: Bool = false) throws -> InstallReport {
        if case .otherHooksPath(let other) = globalStatus(env) {
            throw InstallError("""
                git already has a global core.hooksPath (\(other)), so iNotch will not replace it.
                Add the iNotch line to that folder's pre-push instead, or use `notch install git` per repository.
                """)
        }
        let folder = globalFolder(env)
        for name in hookNames {
            let script = name == "pre-push" ? prePushScript(env, chain: true, ci: ci) : delegateScript
            try Files.write(script, to: "\(folder)/\(name)", executable: true)
        }
        guard Git.run(["config", "--global", "core.hooksPath", folder], environment: env.gitEnvironment) != nil else {
            throw InstallError("could not set git's global core.hooksPath; is git installed?")
        }
        var lines = [
            "wrote \(folder) and set git's global core.hooksPath to it",
            "git push in every repository now shows in the notch; each repository's own hooks still run",
        ]
        if ci { lines.append(ciNote(env)) }
        return InstallReport(lines)
    }

    /// Whether the every-repository hook follows GitHub Actions.
    public static func globalFollowsCI(_ env: InstallEnvironment) -> Bool {
        Files.read("\(globalFolder(env))/pre-push")?.contains(" \(ciFlag)") ?? false
    }

    private static func ciNote(_ env: InstallEnvironment) -> String {
        GitHubCLI.find() == nil
            ? "pushes to GitHub will be followed into GitHub Actions once gh is installed and signed in (brew install gh, then gh auth login)"
            : "pushes to GitHub are followed into GitHub Actions with your gh sign in"
    }

    @discardableResult
    public static func removeGlobal(_ env: InstallEnvironment) throws -> InstallReport {
        switch globalStatus(env) {
        case .installed:
            _ = Git.run(["config", "--global", "--unset", "core.hooksPath"], environment: env.gitEnvironment)
        case .otherHooksPath(let other):
            throw InstallError("git's global core.hooksPath (\(other)) was not set by iNotch; leaving it alone")
        case .notInstalled:
            break
        }
        try? FileManager.default.removeItem(atPath: globalFolder(env))
        return InstallReport(["unset git's global core.hooksPath and removed \(globalFolder(env))"])
    }
}
