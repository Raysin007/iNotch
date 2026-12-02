import SwiftUI

/// STUB view for step 4. Keeps its name and signature.

/// Drop zone and thumbnails along the bottom of the open notch.
struct ShelfStrip: View {
    @ObservedObject var model: NotchViewModel
    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            NotchHint(text: "Drop files here", symbol: "tray.and.arrow.down")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
