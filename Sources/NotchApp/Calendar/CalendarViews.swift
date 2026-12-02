import SwiftUI

/// STUB view for step 5. Keeps its name and signature.

/// One row: the next event, when it starts, and a Join button for video calls.
struct CalendarRow: View {
    @ObservedObject var model: NotchViewModel
    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            NotchHint(text: "No upcoming events", symbol: "calendar")
                .frame(maxWidth: .infinity)
        }
        .frame(height: NotchTheme.Size.controlHeight + 2 * NotchTheme.Spacing.s2)
    }
}
