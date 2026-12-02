import AppKit
import SwiftTerm

/// The one shell that runs in the notch. It is created the first time the
/// terminal tab opens and keeps running while the notch closes and opens, so
/// a long command or an editor survives a trip away from the notch.
///
/// The terminal emulator itself is SwiftTerm (MIT licence,
/// https://github.com/migueldeicaza/SwiftTerm). It parses the escape codes,
/// draws the text and runs the shell on a pseudo terminal. This file only
/// starts it, styles it and notices when the shell exits.
///
/// Swift note: a SwiftUI view is rebuilt often and must not own the shell,
/// so the session owns the AppKit view and SwiftUI only borrows it (see
/// `NotchTerminalHost`). It is the same idea as keeping a DOM node outside a
/// React component's render.
@MainActor
final class NotchTerminalSession: NSObject, ObservableObject {
    static let shared = NotchTerminalSession()

    /// True after the shell exited. The view offers to start a new one.
    @Published private(set) var hasExited = false
    @Published private(set) var exitCode: Int32?
    /// The title the shell or program set, for example the current folder.
    @Published private(set) var title = ""

    /// Holds the terminal view. Stays the same object for the app's life, so
    /// a restarted shell can swap in a fresh terminal view inside it.
    let container = NSView()
    private(set) var terminal: NotchTerminalView?

    private override init() {
        super.init()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
    }

    /// Starts the shell if none is running yet. Cheap to call again.
    func startIfNeeded() {
        guard terminal == nil else { return }
        let view = NotchTerminalView(frame: container.bounds)
        view.autoresizingMask = [.width, .height]
        style(view)
        view.processDelegate = self
        container.addSubview(view)
        terminal = view
        hasExited = false
        exitCode = nil

        let shell = Self.loginShell
        // A leading "-" in the program name is the Unix convention for a
        // login shell, so ~/.zprofile runs and PATH matches Terminal.app.
        let execName = "-" + (shell as NSString).lastPathComponent
        view.startProcess(
            executable: shell,
            args: [],
            environment: Self.environment(shell: shell),
            execName: execName,
            currentDirectory: FileManager.default.homeDirectoryForCurrentUser.path
        )
        NotchLog.debug("terminal", "started \(shell)")
    }

    /// Throws the finished terminal away and starts a new shell.
    func restart() {
        terminal?.removeFromSuperview()
        terminal = nil
        startIfNeeded()
        focus()
    }

    /// Gives the terminal the keyboard. Only works once its window may
    /// become key, which the controller allows while the terminal tab shows.
    func focus() {
        guard let terminal, let window = terminal.window else { return }
        window.makeKey()
        window.makeFirstResponder(terminal)
    }

    /// Ends the shell when the app quits, so no orphan is left behind.
    func stop() {
        terminal?.terminate()
    }

    // MARK: - Setup

    private func style(_ view: NotchTerminalView) {
        view.font = NSFont.monospacedSystemFont(ofSize: NotchTheme.Size.terminalFontSize, weight: .regular)
        view.nativeBackgroundColor = .black
        view.nativeForegroundColor = NSColor(white: 0.92, alpha: 1)
        view.caretColor = .white
        // Option types special characters (é, ©), as in Terminal.app by default.
        view.optionAsMetaKey = false
    }

    /// The user's shell from the account database, which is right even when
    /// the app was started from Finder with almost no environment.
    static var loginShell: String {
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
            let path = String(cString: shell)
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return "/bin/zsh"
    }

    static func environment(shell: String) -> [String] {
        var variables = Terminal.getEnvironmentVariables(termName: "xterm-256color", trueColor: true)
        variables.append("SHELL=\(shell)")
        variables.append("TERM_PROGRAM=iNotch")
        // A minimal PATH for the moment before the login profile runs.
        let inherited = ProcessInfo.processInfo.environment["PATH"] ?? ""
        variables.append("PATH=" + (inherited.isEmpty ? "/usr/bin:/bin:/usr/sbin:/sbin" : inherited))
        return variables
    }
}

// MARK: - SwiftTerm callbacks

extension NotchTerminalSession: LocalProcessTerminalViewDelegate {
    // Swift note: SwiftTerm calls these from the main thread, but its protocol
    // is not marked @MainActor, so `nonisolated` plus `MainActor.assumeIsolated`
    // tells the compiler what is already true at run time.
    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        MainActor.assumeIsolated { self.title = title }
    }

    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        MainActor.assumeIsolated {
            guard source === self.terminal else { return }
            self.hasExited = true
            self.exitCode = exitCode
            NotchLog.debug("terminal", "shell exited with \(exitCode.map(String.init) ?? "a signal")")
        }
    }
}

/// SwiftTerm's view. A subclass so the panel can tell the notch terminal
/// apart from any other view when a shortcut arrives.
final class NotchTerminalView: LocalProcessTerminalView {
    /// A normal Mac app gets Cmd-C and Cmd-V from its Edit menu. iNotch has no
    /// menu bar, so the panel passes those shortcuts here. Returns false for
    /// anything else so the terminal sees the key as usual.
    func handleShortcut(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers?.lowercased()
        else { return false }
        switch key {
        case "c": copy(self)
        case "v": paste(self)
        case "a": selectAll(self)
        case "k":
            // Clear, like Terminal.app: drop the scrollback and redraw.
            clearScrollback()
            send(txt: "\u{0C}")
        default: return false
        }
        return true
    }
}
