import Foundation
import NotchInstall

/// `notch install <shell|claude|git>` and `notch uninstall <...>`: the built in
/// sources. The work is in the NotchInstall library, shared with the app's
/// settings window; this file only maps arguments to it and prints.
enum InstallCommand {
    static func execute(target: String, remove: Bool, parsed: ParsedArguments) throws -> Int32 {
        let env = InstallEnvironment.detect(executable: Bundle.main.executableURL)
        let report: InstallReport
        switch (target, remove) {
        case ("shell", false): report = try ShellHookInstaller.install(env)
        case ("shell", true): report = try ShellHookInstaller.remove(env)
        case ("claude", false): report = try ClaudeHookInstaller.install(env, sound: parsed.has("sound"))
        case ("claude", true): report = try ClaudeHookInstaller.remove(env)
        case ("git", false):
            report = parsed.has("global")
                ? try GitHookInstaller.installGlobal(env, ci: parsed.has("ci"))
                : try GitHookInstaller.installRepository(env, force: parsed.has("force"), ci: parsed.has("ci"))
        case ("git", true):
            report = parsed.has("global") ? try GitHookInstaller.removeGlobal(env) : try GitHookInstaller.removeRepository(env)
        default:
            throw UsageError("unknown install target '\(target)'; use shell, claude or git")
        }
        for line in report.lines { print(line: line) }
        if !remove, !CommandLocator.isBareName(env.command) {
            print(line: "note: notch is not on your PATH, so the hook calls \(env.command) directly")
        }
        return ExitCode.ok
    }
}
