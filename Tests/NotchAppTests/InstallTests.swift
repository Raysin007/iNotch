import Foundation
import Testing
@testable import NotchInstall

/// The installers against a scratch home folder and a scratch global git
/// config, so nothing here touches the real ~/.zshrc, ~/.claude or ~/.gitconfig.
@Suite("Hook installers")
struct InstallTests {
    private func makeEnvironment() throws -> InstallEnvironment {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("notch-install-\(UUID().uuidString)", isDirectory: true).path
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
        // Swift note: `GIT_CONFIG_GLOBAL` makes git read and write this file
        // as the user's global config instead of ~/.gitconfig.
        return InstallEnvironment(
            home: home,
            command: "notch",
            gitEnvironment: ["GIT_CONFIG_GLOBAL": "\(home)/gitconfig", "HOME": home]
        )
    }

    private func read(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }

    @Test("shell: one source line in .zshrc, a snippet file, and both go away")
    func shell() throws {
        let env = try makeEnvironment()
        try "export FOO=1".write(toFile: env.zshrc, atomically: true, encoding: .utf8)
        #expect(!ShellHookInstaller.isInstalled(env))

        try ShellHookInstaller.install(env)
        #expect(ShellHookInstaller.isInstalled(env))
        let zshrc = read(env.zshrc)
        #expect(zshrc.hasPrefix("export FOO=1\n"))
        #expect(zshrc.components(separatedBy: "# iNotch").count == 2, "exactly one marker")
        let snippet = read(ShellHookInstaller.snippetPath(env))
        #expect(snippet.contains("_NOTCH_BIN=notch"))
        #expect(snippet.contains("add-zsh-hook preexec _notch_preexec"))

        // Installing again rewrites the snippet but adds no second line.
        try ShellHookInstaller.install(env)
        #expect(read(env.zshrc).components(separatedBy: "# iNotch").count == 2)

        try ShellHookInstaller.remove(env)
        #expect(!ShellHookInstaller.isInstalled(env))
        #expect(read(env.zshrc) == "export FOO=1\n")
        #expect(!FileManager.default.fileExists(atPath: ShellHookInstaller.snippetPath(env)))
    }

    @Test("shell: a symlinked .zshrc stays a symlink and its target gets the line")
    func shellSymlink() throws {
        let env = try makeEnvironment()
        let target = "\(env.home)/dotfiles-zshrc"
        try "export A=1\n".write(toFile: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(atPath: env.zshrc, withDestinationPath: target)
        try ShellHookInstaller.install(env)
        let attributes = try FileManager.default.attributesOfItem(atPath: env.zshrc)
        #expect(attributes[.type] as? FileAttributeType == .typeSymbolicLink)
        #expect(read(target).contains("# iNotch"))
        try ShellHookInstaller.remove(env)
        #expect(read(target) == "export A=1\n")
    }

    @Test("shell: the snippet decides by elapsed time, skips exec, and survives nounset")
    func shellSnippetShape() throws {
        let env = try makeEnvironment()
        try ShellHookInstaller.install(env)
        let snippet = read(ShellHookInstaller.snippetPath(env))
        #expect(snippet.contains("EPOCHREALTIME - _NOTCH_START < delay"))
        #expect(snippet.contains("(exec|exit|logout)"))
        #expect(snippet.contains("${_NOTCH_WAITER:-}"))
        #expect(snippet.contains("emulate -L zsh"))
        #expect(snippet.contains("local first=\"${1%%$'\\n'*}\""))
    }

    @Test("shell: a path with a space is quoted for the shell")
    func shellQuoting() throws {
        var env = try makeEnvironment()
        env.command = CommandLocator.shellQuoted("/Applications/My Apps/iNotch.app/Contents/Helpers/notch")
        try ShellHookInstaller.install(env)
        #expect(read(ShellHookInstaller.snippetPath(env)).contains("_NOTCH_BIN='/Applications/My Apps/iNotch.app/Contents/Helpers/notch'"))
        #expect(CommandLocator.shellQuoted("it's") == "'it'\\''s'")
    }

    @Test("claude: hooks are merged next to existing ones, replaced on reinstall, removed cleanly")
    func claude() throws {
        let env = try makeEnvironment()
        try FileManager.default.createDirectory(atPath: "\(env.home)/.claude", withIntermediateDirectories: true)
        let existing = #"{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}"#
        try existing.write(toFile: env.claudeSettings, atomically: true, encoding: .utf8)
        #expect(ClaudeHookInstaller.status(env) == .init(installed: false, sound: false))

        try ClaudeHookInstaller.install(env, sound: true)
        #expect(ClaudeHookInstaller.status(env) == .init(installed: true, sound: true))
        var json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: env.claudeSettings))) as! [String: Any]
        #expect(json["model"] as? String == "opus")
        var hooks = json["hooks"] as! [String: Any]
        #expect(Set(hooks.keys) == Set(ClaudeHookInstaller.events))
        #expect((hooks["Stop"] as! [[String: Any]]).count == 2, "the existing Stop hook is kept")
        #expect(FileManager.default.fileExists(atPath: env.claudeSettings + ".bak"))

        // Reinstall without sound replaces rather than duplicates.
        try ClaudeHookInstaller.install(env, sound: false)
        #expect(ClaudeHookInstaller.status(env) == .init(installed: true, sound: false))
        json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: env.claudeSettings))) as! [String: Any]
        hooks = json["hooks"] as! [String: Any]
        #expect((hooks["Stop"] as! [[String: Any]]).count == 2)
        #expect((hooks["PreToolUse"] as! [[String: Any]]).count == 1)

        try ClaudeHookInstaller.remove(env)
        #expect(!ClaudeHookInstaller.status(env).installed)
        json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: env.claudeSettings))) as! [String: Any]
        hooks = json["hooks"] as! [String: Any]
        #expect(Set(hooks.keys) == ["Stop"])
        #expect(json["model"] as? String == "opus")
    }

    @Test("claude: a settings file that is not JSON is left alone")
    func claudeBadFile() throws {
        let env = try makeEnvironment()
        try FileManager.default.createDirectory(atPath: "\(env.home)/.claude", withIntermediateDirectories: true)
        try "not json".write(toFile: env.claudeSettings, atomically: true, encoding: .utf8)
        #expect(throws: InstallError.self) { try ClaudeHookInstaller.install(env, sound: false) }
        #expect(read(env.claudeSettings) == "not json")
    }

    @Test("git, every repository: --ci adds the flag to the hook line, and switching it off removes it")
    func gitGlobalCI() throws {
        let env = try makeEnvironment()
        try GitHookInstaller.installGlobal(env)
        #expect(!GitHookInstaller.globalFollowsCI(env))
        try GitHookInstaller.installGlobal(env, ci: true)
        let script = read(GitHookInstaller.globalFolder(env) + "/pre-push")
        #expect(script.contains(#"hook git-pre-push --git-pid "$PPID" --ci "$@""#))
        #expect(GitHookInstaller.globalFollowsCI(env))
        try GitHookInstaller.installGlobal(env, ci: false)
        #expect(!GitHookInstaller.globalFollowsCI(env))
    }

    @Test("git, every repository: hooks folder, global core.hooksPath, and respect for someone else's")
    func gitGlobal() throws {
        let env = try makeEnvironment()
        #expect(GitHookInstaller.globalStatus(env) == .notInstalled)

        try GitHookInstaller.installGlobal(env)
        #expect(GitHookInstaller.globalStatus(env) == .installed)
        let folder = GitHookInstaller.globalFolder(env)
        for name in GitHookInstaller.hookNames {
            #expect(FileManager.default.isExecutableFile(atPath: "\(folder)/\(name)"), Comment(rawValue: name))
        }
        let prePush = read("\(folder)/pre-push")
        #expect(prePush.contains("hook git-pre-push"))
        #expect(prePush.contains("hooks/pre-push"), "chains to the repository's own hook")
        #expect(read("\(folder)/pre-commit").contains("exec \"$local_hook\""))
        #expect(read("\(env.home)/gitconfig").contains("hooksPath = \(folder)"))

        try GitHookInstaller.removeGlobal(env)
        #expect(GitHookInstaller.globalStatus(env) == .notInstalled)
        #expect(!FileManager.default.fileExists(atPath: folder))

        // Another tool's hooks path is never replaced.
        try "[core]\n\thooksPath = /somewhere/else\n".write(toFile: "\(env.home)/gitconfig", atomically: true, encoding: .utf8)
        #expect(GitHookInstaller.globalStatus(env) == .otherHooksPath("/somewhere/else"))
        #expect(throws: InstallError.self) { try GitHookInstaller.installGlobal(env) }
        #expect(throws: InstallError.self) { try GitHookInstaller.removeGlobal(env) }
        #expect(read("\(env.home)/gitconfig").contains("/somewhere/else"))
    }

    @Test("git, one repository: writes pre-push, refuses to clobber, removes only its own")
    func gitRepository() throws {
        let env = try makeEnvironment()
        let repo = "\(env.home)/repo"
        try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        _ = Git.run(["init", "-q"], environment: env.gitEnvironment, directory: repo)

        try GitHookInstaller.installRepository(env, force: false, directory: repo)
        let path = "\(repo)/.git/hooks/pre-push"
        #expect(FileManager.default.isExecutableFile(atPath: path))
        #expect(read(path).contains("NOTCH=notch"))

        try "#!/bin/sh\necho mine\n".write(toFile: path, atomically: true, encoding: .utf8)
        #expect(throws: InstallError.self) { try GitHookInstaller.installRepository(env, force: false, directory: repo) }
        #expect(throws: InstallError.self) { try GitHookInstaller.removeRepository(env, directory: repo) }
        #expect(read(path).contains("echo mine"))
        try GitHookInstaller.installRepository(env, force: true, directory: repo)
        try GitHookInstaller.removeRepository(env, directory: repo)
        #expect(!FileManager.default.fileExists(atPath: path))

        #expect(throws: InstallError.self) { try GitHookInstaller.installRepository(env, force: false, directory: env.home) }
    }

    @Test("git: a per repository install targets .git/hooks even while the global switch is on")
    func gitRepositoryUnderGlobal() throws {
        let env = try makeEnvironment()
        let repo = "\(env.home)/repo"
        try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        _ = Git.run(["init", "-q"], environment: env.gitEnvironment, directory: repo)
        try GitHookInstaller.installGlobal(env)
        #expect(try GitHookInstaller.repositoryHookPath(env, directory: repo).hasSuffix("/.git/hooks/pre-push"))
        #expect(read("\(GitHookInstaller.globalFolder(env))/pre-commit").contains("--git-common-dir"))
        try GitHookInstaller.removeGlobal(env)
    }
}
