import AppKit
import SwiftUI

/// Lets a shelf thumbnail be dragged out to Finder, the Desktop or any other
/// app that accepts files, and treats a plain click as "open".
///
/// Why AppKit and not SwiftUI's `.onDrag`: dragging a file URL from a SwiftUI
/// view to Finder is unreliable (see research note 11), while AppKit's
/// `beginDraggingSession` with an `NSURL` on the pasteboard is the path Finder
/// itself relies on. The SwiftUI thumbnail is hosted inside the AppKit view.
///
/// Swift note: `NSViewRepresentable` is the bridge that lets an AppKit view
/// appear inside SwiftUI. `makeNSView` creates it once, `updateNSView` runs
/// every time the SwiftUI inputs change.
struct ShelfDragSource<Content: View>: NSViewRepresentable {
    var url: URL
    var image: NSImage
    var onClick: () -> Void
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> ShelfDragView {
        let view = ShelfDragView()
        let host = NSHostingView(rootView: content)
        host.frame = view.bounds
        host.autoresizingMask = [.width, .height]
        view.addSubview(host)
        view.hosting = host
        view.url = url
        view.image = image
        view.onClick = onClick
        return view
    }

    func updateNSView(_ view: ShelfDragView, context: Context) {
        view.url = url
        view.image = image
        view.onClick = onClick
        (view.hosting as? NSHostingView<Content>)?.rootView = content
    }
}

/// The AppKit view that watches the mouse and starts the drag.
///
/// It takes every mouse event for its area (see `hitTest`), so the SwiftUI
/// content inside is display only. Clickable controls belong outside it, for
/// example as a SwiftUI overlay, which SwiftUI hit tests before this view.
final class ShelfDragView: NSView, NSDraggingSource {
    var url: URL?
    var image: NSImage?
    var onClick: () -> Void = {}
    var hosting: NSView?

    /// How far the pointer moves with the button down before it counts as a
    /// drag rather than a slightly shaky click.
    private let dragThreshold: CGFloat = 4

    private var mouseDownEvent: NSEvent?
    private var isDragging = false

    /// Respond to the first click even though the panel never becomes key.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Route every hit inside this view to the view itself, never to the hosted
    /// SwiftUI content, so `mouseDown` below always sees the click.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func layout() {
        super.layout()
        hosting?.frame = bounds
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent, !isDragging, let url else { return }
        let dx = event.locationInWindow.x - start.locationInWindow.x
        let dy = event.locationInWindow.y - start.locationInWindow.y
        guard (dx * dx + dy * dy).squareRoot() >= dragThreshold else { return }

        isDragging = true
        beginDrag(of: url, from: start)
    }

    override func mouseUp(with event: NSEvent) {
        if !isDragging, mouseDownEvent != nil {
            onClick()
        }
        mouseDownEvent = nil
        isDragging = false
    }

    // MARK: Drag session

    private func beginDrag(of url: URL, from event: NSEvent) {
        // An NSURL on the pasteboard is what Finder reads as "a file". The
        // receiver decides what to do with it; Finder copies.
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(dragImageFrame(), contents: image)

        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        NotchLog.debug("shelf", "drag out started for \(url.lastPathComponent)")
    }

    /// The image under the pointer, fitted inside this view's bounds so a
    /// wide or tall thumbnail keeps its proportions.
    private func dragImageFrame() -> NSRect {
        guard let image, image.size.width > 0, image.size.height > 0 else { return bounds }
        let scale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        return NSRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    // MARK: NSDraggingSource

    /// Copy only. The shelf never moves the original file anywhere.
    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let outcome = operation == [] ? "cancelled" : "finished"
        NotchLog.debug("shelf", "drag out \(outcome) for \(url?.lastPathComponent ?? "?")")
        mouseDownEvent = nil
        isDragging = false
    }
}
