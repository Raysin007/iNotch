import AppKit
import SwiftUI

/// The transparent, borderless window that floats above the menu bar and hosts the notch UI.
final class NotchPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true

        // Above the menu bar, so we can draw over the notch area.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)

        // Visible on every Space and next to full screen apps, never in the window cycle.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        // Closed by default: let clicks fall through to whatever is underneath.
        ignoresMouseEvents = true
    }

    /// True only while the terminal tab shows. Then a click in the terminal,
    /// or on its tab, gives the panel the keyboard. The rest of the time the
    /// notch never steals keyboard focus from the app the user is working in.
    /// `.nonactivatingPanel` lets it take keys without bringing iNotch to the
    /// front, so the menu bar and the other app stay as they were.
    var allowsKey = false

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// Clipboard and clear shortcuts for the notch terminal, which has no Edit
    /// menu to get them from.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, let terminal = firstResponder as? NotchTerminalView, terminal.handleShortcut(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // AppKit normally pushes windows below the menu bar. We want to sit on top of it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Hosting view that reacts to the first click even though the panel is never key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
