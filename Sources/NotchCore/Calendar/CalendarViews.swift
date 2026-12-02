import AppKit
import SwiftUI

enum CalendarMonthLayout {
    static func startOfMonth(containing date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    static func dates(in month: Date, calendar: Calendar) -> [Date?] {
        guard
            let interval = calendar.dateInterval(of: .month, for: month),
            let dayRange = calendar.range(of: .day, in: .month, for: interval.start)
        else {
            return []
        }

        let leadingDays = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        var dates = Array<Date?>(repeating: nil, count: leadingDays)
        for day in dayRange {
            dates.append(calendar.date(byAdding: .day, value: day - dayRange.lowerBound, to: interval.start))
        }
        dates.append(contentsOf: repeatElement(nil, count: (7 - dates.count % 7) % 7))
        return dates
    }
}

/// A navigable month grid with the current day highlighted.
struct CalendarMonthView: View {
    @ObservedObject var model: NotchViewModel
    @StateObject private var displayedMonth = Local(
        CalendarMonthLayout.startOfMonth(containing: Date(), calendar: .current)
    )

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    private var monthDates: [Date?] {
        CalendarMonthLayout.dates(in: displayedMonth.value, calendar: calendar)
    }

    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...]) + Array(symbols[..<first])
    }

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            VStack(spacing: NotchTheme.Spacing.s1) {
                HStack(spacing: NotchTheme.Spacing.s1) {
                    Text(displayedMonth.value.formatted(.dateTime.month(.wide).year()))
                        .font(NotchTheme.Font.bodyStrong)
                        .foregroundStyle(NotchTheme.textPrimary)

                    Spacer(minLength: 0)

                    if case .unavailable(let message) = model.calendarStatus {
                        Image(systemName: "calendar.badge.exclamationmark")
                            .font(NotchTheme.Font.label)
                            .foregroundStyle(NotchTheme.warning)
                            .help(message)
                    }
                }

                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(weekdays.indices, id: \.self) { index in
                        Text(weekdays[index])
                            .font(NotchTheme.Font.label)
                            .foregroundStyle(NotchTheme.textTertiary)
                            .frame(maxWidth: .infinity)
                    }

                    ForEach(monthDates.indices, id: \.self) { index in
                        dayCell(monthDates[index])
                    }
                }

                HStack {
                    Button {
                        moveMonth(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(NotchButtonStyle())
                    .accessibilityLabel("Previous month")

                    Spacer(minLength: 0)

                    Button("Today", action: showCurrentMonth)
                        .buttonStyle(NotchButtonStyle())

                    Spacer(minLength: 0)

                    Button {
                        moveMonth(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(NotchButtonStyle())
                    .accessibilityLabel("Next month")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .animation(NotchTheme.quick, value: displayedMonth.value)
    }

    @ViewBuilder
    private func dayCell(_ date: Date?) -> some View {
        if let date {
            let isToday = calendar.isDateInToday(date)
            let hasNextEvent = model.nextEvent.map { calendar.isDate(date, inSameDayAs: $0.start) } ?? false

            ZStack {
                Circle()
                    .fill(isToday ? NotchTheme.accent : .clear)
                    .frame(width: 18, height: 18)
                Text(String(calendar.component(.day, from: date)))
                    .font(NotchTheme.Font.caption)
                    .foregroundStyle(isToday ? NotchTheme.surface : NotchTheme.textPrimary)
                if hasNextEvent {
                    Circle()
                        .fill(NotchTheme.success)
                        .frame(width: 3, height: 3)
                        .offset(y: 8)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 18)
            .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        } else {
            Color.clear
                .frame(height: 18)
                .accessibilityHidden(true)
        }
    }

    private func moveMonth(by offset: Int) {
        guard let date = calendar.date(byAdding: .month, value: offset, to: displayedMonth.value) else {
            NotchLog.error("calendar", "could not change the displayed month")
            return
        }
        displayedMonth.value = CalendarMonthLayout.startOfMonth(containing: date, calendar: calendar)
    }

    private func showCurrentMonth() {
        displayedMonth.value = CalendarMonthLayout.startOfMonth(containing: Date(), calendar: calendar)
    }
}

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
