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
        #
        # How it decides: preexec notes the start time and starts a waiter that
        # posts the activity after the delay. precmd measures the elapsed time.
        # Under the delay, the waiter is still sleeping, so killing it means
        # nothing was shown. At or over the delay, done or fail is always sent
        # with the title, which finishes the activity or creates a finished one,
        # so a push that raced the end of the command never stays running.
        zmodload zsh/datetime 2>/dev/null
        _NOTCH_BIN=\(env.command)
        _notch_preexec() {
          emulate -L zsh
          _NOTCH_WAITER=
          command -v "$_NOTCH_BIN" >/dev/null 2>&1 || return 0
          # exec replaces the shell, so no precmd would ever close the activity.
          [[ "$1" =~ '^[[:space:]]*(exec|exit|logout)([[:space:]]|$)' ]] && return 0
          local first="${1%%$'\\n'*}"
          _NOTCH_CMD="${first[1,60]}"
          _NOTCH_ID="sh-$$-$RANDOM$RANDOM"
          _NOTCH_START=$EPOCHREALTIME
          local delay="${NOTCH_MIN_SECONDS:-10}"
          # The subshell keeps job control quiet; &! disowns it.
          ( sleep "$delay"; "$_NOTCH_BIN" push "$_NOTCH_CMD" --id "$_NOTCH_ID" --icon terminal --source shell ) >/dev/null 2>&1 &!
          _NOTCH_WAITER=$!
        }
        _notch_precmd() {
          local rc=$?
          emulate -L zsh
          [[ -n "${_NOTCH_WAITER:-}" ]] || return 0
          local delay="${NOTCH_MIN_SECONDS:-10}"
          if (( EPOCHREALTIME - _NOTCH_START < delay )); then
            # Still in its sleep, so this pid is certainly our waiter.
            kill "$_NOTCH_WAITER" 2>/dev/null
          elif (( rc == 0 )); then
            "$_NOTCH_BIN" done "$_NOTCH_CMD" --id "$_NOTCH_ID" >/dev/null 2>&1 &!
          else
            "$_NOTCH_BIN" fail "$_NOTCH_CMD" --id "$_NOTCH_ID" --subtitle "exit $rc" >/dev/null 2>&1 &!
          fi
          _NOTCH_WAITER=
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
