import AppKit
import SwiftUI

/// One row: the next event, when it starts, and a Join button for video calls.
/// Sits at the bottom of the right column of the open notch.
struct CalendarRow: View {
    @ObservedObject var model: NotchViewModel

    /// The clock the relative time is computed from. Ticks every 30 seconds so
    /// "in 12 min" keeps up without redrawing the notch every second.
    /// (Local stands in for @State, see Theme/NotchTheme.swift.)
    @StateObject private var now = Local(Date())

    private let tickSeconds: UInt64 = 30

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: NotchTheme.Size.controlHeight + 2 * NotchTheme.Spacing.s2)
        .animation(NotchTheme.spring, value: model.nextEvent)
        .animation(NotchTheme.spring, value: model.calendarStatus)
        // Swift note: `.task(id:)` runs this async block when the view appears
        // and starts it again whenever `id` changes, cancelling the old run.
        // Keying it on the event means a new event gets a fresh clock at once.
        .task(id: model.nextEvent) {
            now.value = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: tickSeconds * 1_000_000_000)
                guard !Task.isCancelled else { return }
                now.value = Date()
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.calendarStatus {
        case .unavailable(let message):
            NotchHint(text: message, symbol: "calendar.badge.exclamationmark")
        case .idle, .active:
            if let event = model.nextEvent {
                eventRow(event)
            } else {
                NotchHint(text: "No events in the next 24 hours", symbol: "calendar")
            }
        }
    }

    private func eventRow(_ event: CalendarEvent) -> some View {
        HStack(spacing: NotchTheme.Spacing.s2) {
            Circle()
                .fill(calendarColor(for: event))
                .frame(width: NotchTheme.Spacing.s2, height: NotchTheme.Spacing.s2)

            Text(event.title)
                .font(NotchTheme.Font.bodyStrong)
                .foregroundStyle(NotchTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: NotchTheme.Spacing.s1)

            Text(CalendarTimeText.text(for: event, now: now.value))
                .font(NotchTheme.Font.number)
                .foregroundStyle(NotchTheme.textSecondary)
                .lineLimit(1)

            if let joinURL = event.joinURL {
                Button("Join") {
                    NotchLog.debug("calendar", "opening join link for \(event.title)")
                    NSWorkspace.shared.open(joinURL)
                }
                .buttonStyle(NotchButtonStyle(prominent: true))
            }
        }
    }

    private func calendarColor(for event: CalendarEvent) -> Color {
        guard let components = event.calendarColor else { return NotchTheme.textSecondary }
        return Color(red: components.red, green: components.green, blue: components.blue)
    }
}
