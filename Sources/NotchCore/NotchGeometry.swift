import AppKit

/// Everything we need to know about where the notch is on a given screen.
/// All rects are in global screen coordinates (origin at bottom left).
struct NotchGeometry {
    /// Full frame of the screen the notch lives on.
    let screenFrame: CGRect
    /// Size of the physical notch, or of the fallback pill on screens without one.
    let notchSize: CGSize
    /// False on external displays and older Macs, where we draw a pill instead.
    let hasPhysicalNotch: Bool

    /// Fallback pill width for screens without a notch.
    private static let fallbackWidth: CGFloat = 190
    /// Fallback height if the menu bar height cannot be measured.
    private static let fallbackHeight: CGFloat = 24

    init(screen: NSScreen) {
        screenFrame = screen.frame

        let topInset = screen.safeAreaInsets.top
        if topInset > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            // The notch is the gap between the two usable menu bar areas.
            let width = screen.frame.width - left.width - right.width
            notchSize = CGSize(width: max(width, 100), height: topInset)
            hasPhysicalNotch = true
        } else {
            // No notch: match the menu bar height so the pill sits inside it.
            let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
            let height = menuBarHeight > 0 ? menuBarHeight : Self.fallbackHeight
            notchSize = CGSize(width: Self.fallbackWidth, height: height)
            hasPhysicalNotch = false
        }
    }

    /// The notch itself, top centre of the screen.
    var notchRect: CGRect {
        CGRect(
            x: screenFrame.midX - notchSize.width / 2,
            y: screenFrame.maxY - notchSize.height,
            width: notchSize.width,
            height: notchSize.height
        )
    }

    /// Slightly larger than the notch so the pointer does not need to be pixel perfect.
    /// Extends above the screen edge because the pointer can sit exactly on it.
    var hotZone: CGRect {
        notchRect.insetBy(dx: -10, dy: -6)
    }

    /// A rect of the given size hanging from the top centre of the screen.
    func topCenteredRect(size: CGSize) -> CGRect {
        CGRect(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// Picks the screen to show the notch on: the built-in notched display if there
    /// is one, otherwise the main screen.
    static func preferredScreen() -> NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }
}
