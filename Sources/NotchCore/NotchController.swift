import AppKit
import Combine
import SwiftUI

/// Owns the panel, tracks the pointer and decides when the notch opens and closes.
@MainActor
final class NotchController {
    let model = NotchViewModel()

    private var panel: NotchPanel?
    private var geometry: NotchGeometry?
    private var eventMonitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var closeTask: Task<Void, Never>?
    private var modelSubscription: AnyCancellable?
    private var keyObservers: [NSObjectProtocol] = []

    /// Transparent margin around the open shape, so its shadow is not clipped.
    private let panelMargin: CGFloat = 40

    /// How long the pointer must stay outside before the notch closes.
    private let closeDelay: UInt64 = 250_000_000 // nanoseconds

    // MARK: - Lifecycle

    func start() {
        rebuildPanel()
        installMouseMonitors()

        // Reposition when displays are plugged in, unplugged or change resolution.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.rebuildPanel()
            }
        }

        // The panel only takes clicks while the notch is open. `objectWillChange`
        // fires before the model changes, so wait one run loop turn and read
        // the new state then.
        modelSubscription = model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncPanelInteractivity()
                self?.syncKeyboard()
            }
    }

    /// Lets the panel take the keyboard only while the terminal shows. A
    /// panel that already has it keeps it while the user switches to another
    /// tab, because handing it back means hiding the window for a moment,
    /// which flickers. It goes back when the notch closes or the user clicks
    /// elsewhere.
    private func syncKeyboard() {
        guard let panel else { return }
        let wantsKeys = model.isOpen && (model.openTab == .terminal || panel.isKeyWindow)
        guard panel.allowsKey != wantsKeys else { return }
        panel.allowsKey = wantsKeys
        if !wantsKeys, panel.isKeyWindow {
            // Ordering the key window out makes macOS give the keyboard back
            // to the app that had it. The panel comes straight back.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private func observeKeyStatus(of panel: NSPanel) {
        let center = NotificationCenter.default
        keyObservers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.model.isTerminalFocused else { return }
                self.model.isTerminalFocused = true
                NotchLog.debug("terminal", "has the keyboard")
            }
        })
        keyObservers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.model.isTerminalFocused else { return }
                self.model.isTerminalFocused = false
                NotchLog.debug("terminal", "gave the keyboard back")
                // The user clicked somewhere else. Close if the pointer is
                // already outside, as a plain hover would have.
                if let openRect = self.openRect, !openRect.contains(NSEvent.mouseLocation) {
                    self.scheduleClose()
                }
            }
        })
    }

    // MARK: - Panel

    /// Size of the panel: the open shape plus the shadow margin on the sides and bottom.
    private var panelSize: CGSize {
        CGSize(
            width: model.openSize.width + 2 * panelMargin,
            height: model.openSize.height + panelMargin
        )
    }

    private func rebuildPanel() {
        guard let screen = NotchGeometry.preferredScreen() else { return }

        let geometry = NotchGeometry(screen: screen)
        self.geometry = geometry
        model.notchSize = geometry.notchSize

        let frame = geometry.topCenteredRect(size: panelSize)

        if let panel {
            panel.setFrame(frame, display: true)
        } else {
            let panel = NotchPanel(contentRect: frame)
            panel.contentView = FirstMouseHostingView(rootView: NotchView(model: model))
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            self.panel = panel
            observeKeyStatus(of: panel)
        }
    }

    private func syncPanelInteractivity() {
        guard let panel else { return }
        // Open content takes clicks, and so does the alert banner, so a
        // finished activity can be clicked to open its link.
        let interactive = model.isOpen || model.presentation == .alert
        if panel.ignoresMouseEvents == interactive {
            panel.ignoresMouseEvents = !interactive
        }
    }

    // MARK: - Pointer tracking

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]

        // Global: pointer events delivered to other apps (the normal case, since
        // this app never becomes active). Mouse moves need no Accessibility
        // permission, only key events do.
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pointerMoved()
            }
        }

        // Local: pointer events delivered to our own panel.
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.pointerMoved()
            }
            return event
        }

        if let global { eventMonitors.append(global) }
        if let local { eventMonitors.append(local) }
    }

    /// The rect the pointer may roam in without the notch closing.
    private var openRect: CGRect? {
        geometry?.topCenteredRect(size: model.openSize).insetBy(dx: -8, dy: -8)
    }

    /// The area that opens the notch: the notch itself, plus whatever the shape
    /// currently covers (the compact wings or the alert banner).
    private var hotZone: CGRect? {
        guard let geometry else { return nil }
        let shape = geometry.topCenteredRect(size: model.currentSize).insetBy(dx: -10, dy: -6)
        return geometry.hotZone.union(shape)
    }

    private func pointerMoved() {
        guard geometry != nil else { return }
        let pointer = NSEvent.mouseLocation

        if model.isHovering {
            if let openRect, openRect.contains(pointer) {
                cancelScheduledClose()
            } else {
                scheduleClose()
            }
        } else if let hotZone, hotZone.contains(pointer) {
            open()
        }
    }

    // MARK: - Open and close

    private func open() {
        cancelScheduledClose()
        guard !model.isHovering else { return }

        model.isHovering = true

        // A light trackpad tap, like the system uses for alignment guides.
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    private func close() {
        closeTask = nil
        guard model.isHovering else { return }
        model.isHovering = false
        // A drag that left the notch should not keep it open either.
        model.isDragHovering = false
    }

    private func scheduleClose() {
        guard closeTask == nil else { return }

        closeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: self.closeDelay)
            guard !Task.isCancelled else { return }

            // The pointer may have come back without us seeing an event for it.
            if let openRect = self.openRect, openRect.contains(NSEvent.mouseLocation) {
                self.closeTask = nil
                return
            }
            // Someone is typing in the terminal. Stay open until they click
            // elsewhere; the resign key observer closes it then. On another
            // tab nobody is typing, so the notch closes on leave as usual.
            if self.model.isTerminalFocused, self.model.openTab == .terminal {
                self.closeTask = nil
                return
            }
            self.close()
        }
    }

    private func cancelScheduledClose() {
        closeTask?.cancel()
        closeTask = nil
    }
}
