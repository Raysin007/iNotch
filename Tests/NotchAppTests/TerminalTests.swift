import AppKit
import Testing
@testable import NotchCore

/// Runs the real notch shell: starts it, types into it, reads the screen
/// back, exits it and starts a new one. Nothing is drawn on screen.
@Suite("Notch terminal", .serialized)
@MainActor
struct TerminalTests {
    /// Waits up to `seconds` for `condition`, checking every 50 ms.
    private func wait(_ seconds: Double = 8, until condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    private func screenText(_ view: NotchTerminalView) -> String {
        view.selectAll(nil)
        defer { view.selectNone() }
        return view.getSelection() ?? ""
    }

    @Test("the login shell runs commands and shows their output")
    func runsCommands() async throws {
        let session = NotchTerminalSession.shared
        session.container.frame = NSRect(x: 0, y: 0, width: 600, height: 220)
        session.startIfNeeded()
        let view = try #require(session.terminal)
        #expect(!session.hasExited)

        // The arithmetic proves the shell ran it, not that the text echoed back.
        view.send(txt: "echo notch-$((40 + 2))\r")
        #expect(await wait { screenText(view).contains("notch-42") })

        // Starting again while it runs keeps the same shell.
        session.startIfNeeded()
        #expect(session.terminal === view)
    }

    @Test("exit is noticed and a new shell can be started")
    func exitAndRestart() async throws {
        let session = NotchTerminalSession.shared
        session.startIfNeeded()
        let first = try #require(session.terminal)
        first.send(txt: "exit 3\r")
        #expect(await wait { session.hasExited })
        #expect(session.exitCode == 3)

        session.restart()
        #expect(!session.hasExited)
        let second = try #require(session.terminal)
        #expect(second !== first)
        second.send(txt: "echo again-$((1 + 1))\r")
        #expect(await wait { screenText(second).contains("again-2") })
        session.stop()
    }

    @Test("the shell comes from the account database and the environment says xterm-256color")
    func environment() {
        #expect(FileManager.default.isExecutableFile(atPath: NotchTerminalSession.loginShell))
        let variables = NotchTerminalSession.environment(shell: "/bin/zsh")
        #expect(variables.contains("TERM=xterm-256color"))
        #expect(variables.contains("SHELL=/bin/zsh"))
        #expect(variables.contains { $0.hasPrefix("PATH=") })
    }
}
