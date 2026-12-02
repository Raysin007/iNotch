import SwiftUI

/// Root view inside the panel. Draws the black notch shape and, when open, the content.
struct NotchView: View {
    @ObservedObject var model: NotchViewModel

    /// One spring for everything so the shape and content move together.
    private let spring = Animation.spring(response: 0.38, dampingFraction: 0.78)

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)
                .fill(Color.black)
                .shadow(
                    color: .black.opacity(model.isOpen ? 0.35 : 0),
                    radius: 14,
                    y: 8
                )

            if model.isOpen {
                OpenContentView()
                    // Keep content clear of the physical notch and the side curves.
                    .padding(.top, model.notchSize.height + 6)
                    .padding(.horizontal, model.topRadius + 18)
                    .padding(.bottom, 16)
                    .transition(
                        .opacity.combined(with: .scale(scale: 0.92, anchor: .top))
                    )
            }
        }
        .frame(width: model.currentSize.width, height: model.currentSize.height)
        // Pin to the top centre of the (larger) transparent panel.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: model.isOpen)
    }
}

/// Placeholder for the expanded state. Later steps replace this with live
/// activities, now playing, the file shelf and the calendar.
struct OpenContentView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)

            Text("Notch shell is running")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)

            Text("Move the pointer away to close")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
