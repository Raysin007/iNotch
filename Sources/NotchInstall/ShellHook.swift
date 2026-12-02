import Foundation

/// Shows any zsh command that runs longer than ten seconds. The snippet
/// lives in its own file under Application Support, so an upgrade can
/// rewrite it, and one `source` line in ~/.zshrc loads it.
public enum ShellHookInstaller {
    public static let marker = "# iNotch"

    public static func snippetPath(_ env: InstallEnvironment) -> String { "\(env.supportFolder)/notch.zsh" }

    public static func isInstalled(_ env: InstallEnvironment) -> Bool {
        Files.read(env.zshrc)?.contains(marker) == true
    }

    static func snippet(_ env: InstallEnvironment) -> String {
        """
        # iNotch shell hook. Shows a command in the notch once it has run for
        # NOTCH_MIN_SECONDS (default 10) and announces how it ended.
        # Written by iNotch Settings or `notch install shell`; switch it off
        # there or with `notch uninstall shell`.
        _NOTCH_BIN=\(env.command)
        _notch_preexec() {
          command -v "$_NOTCH_BIN" >/dev/null 2>&1 || return 0
          _NOTCH_CMD="${1:0:60}"
          _NOTCH_ID="sh-$$-$RANDOM"
          # A detached waiter posts the activity only if the command is still
          # running after the delay. The subshell keeps job control quiet.
          _NOTCH_WAITER=$( ( sleep "${NOTCH_MIN_SECONDS:-10}"; "$_NOTCH_BIN" push "$_NOTCH_CMD" --id "$_NOTCH_ID" --icon terminal --source shell ) >/dev/null 2>&1 & echo $! )
        }
        _notch_precmd() {
          local rc=$?
          [[ -n "$_NOTCH_WAITER" ]] || return 0
          if kill "$_NOTCH_WAITER" 2>/dev/null; then
            : # finished before the delay, so nothing was shown
          elif (( rc == 0 )); then
            "$_NOTCH_BIN" done "$_NOTCH_CMD" --id "$_NOTCH_ID" >/dev/null 2>&1
          else
            "$_NOTCH_BIN" fail "$_NOTCH_CMD" --id "$_NOTCH_ID" --subtitle "exit $rc" >/dev/null 2>&1
          fi
          unset _NOTCH_WAITER _NOTCH_CMD _NOTCH_ID
        }
        autoload -Uz add-zsh-hook
        add-zsh-hook preexec _notch_preexec
        add-zsh-hook precmd _notch_precmd

        """
    }

    static let sourceLine =
        "[ -f \"$HOME/Library/Application Support/Notch/notch.zsh\" ] && source \"$HOME/Library/Application Support/Notch/notch.zsh\" \(marker)"

    @discardableResult
    public static func install(_ env: InstallEnvironment) throws -> InstallReport {
        let path = snippetPath(env)
        try Files.write(snippet(env), to: path)

        var lines: [String] = []
        var contents = Files.read(env.zshrc) ?? ""
        if contents.contains(marker) {
            lines.append("updated \(path); ~/.zshrc already loads it")
        } else {
            if !contents.isEmpty, !contents.hasSuffix("\n") { contents += "\n" }
            contents += sourceLine + "\n"
            try Files.write(contents, to: env.zshrc)
            lines.append("wrote \(path) and added one line to ~/.zshrc")
        }
        lines.append("open a new terminal, or run: source ~/.zshrc")
        lines.append("commands longer than 10 seconds now show in the notch (set NOTCH_MIN_SECONDS to change)")
        return InstallReport(lines)
    }

    @discardableResult
    public static func remove(_ env: InstallEnvironment) throws -> InstallReport {
        if let contents = Files.read(env.zshrc), contents.contains(marker) {
            let kept = contents.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.contains(marker) }
                .joined(separator: "\n")
            try Files.write(kept, to: env.zshrc)
        }
        try? FileManager.default.removeItem(atPath: snippetPath(env))
        return InstallReport([
            "removed the iNotch line from ~/.zshrc and \(snippetPath(env))",
            "open a new terminal for the change to take effect",
        ])
    }
}
