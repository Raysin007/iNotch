import AppKit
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
        }
    }

    // MARK: - Pointer tracking

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]

        // Global: pointer events delivered to other apps (the normal case, since
        // this app never becomes active).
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

    private func pointerMoved() {
        guard let geometry else { return }
        let pointer = NSEvent.mouseLocation

        if model.isOpen {
            if let openRect, openRect.contains(pointer) {
                cancelScheduledClose()
            } else {
                scheduleClose()
            }
        } else if geometry.hotZone.contains(pointer) {
            open()
        }
    }

    // MARK: - Open and close

    private func open() {
        cancelScheduledClose()
        guard !model.isOpen else { return }

        model.isOpen = true
        panel?.ignoresMouseEvents = false

        // A light trackpad tap, like the system uses for alignment guides.
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
    }

    private func close() {
        closeTask = nil
        guard model.isOpen else { return }

        model.isOpen = false
        // Closed again: clicks around the notch go to the apps underneath.
        panel?.ignoresMouseEvents = true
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
            self.close()
        }
    }

    private func cancelScheduledClose() {
        closeTask?.cancel()
        closeTask = nil
    }
}
