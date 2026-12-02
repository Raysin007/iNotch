import SwiftUI

/// State shared between the controller (AppKit side) and the SwiftUI view.
@MainActor
final class NotchViewModel: ObservableObject {
    /// True while the notch is expanded.
    @Published var isOpen = false

    /// Size of the physical notch (or fallback pill). Set by the controller.
    @Published var notchSize = CGSize(width: 190, height: 32)

    /// Size of the expanded panel content.
    let openSize = CGSize(width: 560, height: 190)

    /// Radius of the small outward curves where the shape meets the screen edge.
    var topRadius: CGFloat { isOpen ? 14 : 6 }

    /// Radius of the two bottom corners.
    var bottomRadius: CGFloat { isOpen ? 26 : 10 }

    /// The closed shape is the notch plus the two "ears" that flare out at the top.
    var closedSize: CGSize {
        CGSize(width: notchSize.width + 2 * 6, height: notchSize.height)
    }

    var currentSize: CGSize { isOpen ? openSize : closedSize }
}
