import AppKit
import SwiftUI

/// The terminal tab of the open notch: a rounded card holding the shell.
struct NotchTerminalPanel: View {
    @ObservedObject var session: NotchTerminalSession = .shared

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            NotchTerminalHost(session: session)
                .overlay {
                    if session.hasExited {
                        exitedOverlay
                    }
                }
        }
        .onAppear { session.startIfNeeded() }
    }

    private var exitedOverlay: some View {
        VStack(spacing: NotchTheme.Spacing.s2) {
            Text(session.exitCode.map { "Shell exited with code \($0)" } ?? "Shell exited")
                .font(NotchTheme.Font.bodyStrong)
                .foregroundStyle(NotchTheme.textPrimary)
            Button("New shell") { session.restart() }
                .buttonStyle(NotchButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NotchTheme.surface.opacity(0.85))
    }
}

/// Puts the session's AppKit container into SwiftUI. SwiftUI may build and
/// throw away this wrapper many times; the container and the shell inside
/// it live on in the session.
struct NotchTerminalHost: NSViewRepresentable {
    let session: NotchTerminalSession

    func makeNSView(context: Context) -> NSView {
        let host = TerminalHostView()
        host.onWindow = { [weak session] in session?.focusIfRequested() }
        return host
    }

    func updateNSView(_ host: NSView, context: Context) {
        let container = session.container
        if container.superview !== host {
            container.removeFromSuperview()
            container.frame = host.bounds
            container.autoresizingMask = [.width, .height]
            host.addSubview(container)
        }
    }
}

/// Tells the session when the terminal lands in a window, which is the first
/// moment it can take the keyboard.
final class TerminalHostView: NSView {
    var onWindow: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            // Wait one turn so SwiftUI has finished placing the view.
            DispatchQueue.main.async { [weak self] in self?.onWindow?() }
        }
    }
}

extension NotchTerminalSession {
    /// Set when the user clicked the terminal tab, so the first time the view
    /// shows it takes the keyboard. A notch opened by hover never does.
    private static var focusRequested = false

    func requestFocus() {
        Self.focusRequested = true
        focusIfRequested()
    }

    func focusIfRequested() {
        guard Self.focusRequested, terminal?.window != nil else { return }
        Self.focusRequested = false
        focus()
    }
}

// MARK: - Tabs

/// The two icons in the top left corner of the open notch: home (now
/// playing, activities, calendar, shelf) and the terminal.
struct NotchTabBar: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s1) {
            tab(.home, symbol: "house.fill", help: "Home")
            tab(.terminal, symbol: "terminal.fill", help: "Terminal")
            if model.isMonitorEnabled {
                tab(.monitor, symbol: "gauge.with.dots.needle.67percent", help: "System monitor")
            }
        }
    }

    private func tab(_ tab: NotchViewModel.OpenTab, symbol: String, help: String) -> some View {
        Button {
            select(tab)
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(NotchTabButtonStyle(isSelected: model.openTab == tab))
        .help(help)
    }

    private func select(_ tab: NotchViewModel.OpenTab) {
        guard model.openTab != tab else {
            if tab == .terminal { NotchTerminalSession.shared.requestFocus() }
            return
        }
        withAnimation(NotchTheme.quick) { model.openTab = tab }
        if tab == .terminal {
            NotchTerminalSession.shared.requestFocus()
        }
    }
}

/// A small round icon button that stays filled while its tab is showing.
struct NotchTabButtonStyle: ButtonStyle {
    var isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NotchTheme.Font.iconSmall)
            .foregroundStyle(isSelected ? NotchTheme.textPrimary : NotchTheme.textSecondary)
            .frame(width: NotchTheme.Size.tabButton, height: NotchTheme.Size.tabButton)
            .background(
                Circle().fill(
                    configuration.isPressed ? NotchTheme.fillPressed
                        : isSelected ? NotchTheme.fillHover : Color.clear
                )
            )
            .contentShape(Circle())
            .animation(NotchTheme.quick, value: isSelected)
    }
}
