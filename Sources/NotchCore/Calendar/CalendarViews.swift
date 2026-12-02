import AppKit
import SwiftUI

enum CalendarMonthLayout {
    /// Six weeks always fit a month, so the grid never changes height.
    static let rows = 6
    static let cells = rows * 7

    static func startOfMonth(containing date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    /// The month's days in grid order, padded with nil to whole weeks.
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

    /// `dates(in:calendar:)` padded to exactly six weeks, so a four week
    /// February and a six week month draw the same number of rows.
    static func paddedDates(in month: Date, calendar: Calendar) -> [Date?] {
        var dates = dates(in: month, calendar: calendar)
        if dates.count < cells {
            dates.append(contentsOf: repeatElement(nil, count: cells - dates.count))
        }
        return Array(dates.prefix(cells))
    }
}

/// A month grid with today highlighted and a dot on days that have events.
/// Every row has a fixed height, so moving between months never changes the
/// size of the card or of anything next to it.
struct CalendarMonthView: View {
    @ObservedObject var model: NotchViewModel
    @StateObject private var displayedMonth = Local(
        CalendarMonthLayout.startOfMonth(containing: Date(), calendar: .current)
    )

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...]) + Array(symbols[..<first])
    }

    private var isShowingCurrentMonth: Bool {
        calendar.isDate(displayedMonth.value, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            VStack(spacing: NotchTheme.Spacing.s1) {
                header
                    .frame(height: NotchTheme.Size.calendarHeader)

                weekdayRow
                    .frame(height: NotchTheme.Size.calendarWeekdayRow)

                grid
                    .frame(height: CGFloat(CalendarMonthLayout.rows) * NotchTheme.Size.dayCell)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    /// Month name (click it to come back to this month), a warning when the
    /// calendar is unavailable, and the previous and next month buttons.
    private var header: some View {
        HStack(spacing: NotchTheme.Spacing.s1) {
            Button(displayedMonth.value.formatted(.dateTime.month(.wide).year()), action: showCurrentMonth)
                .buttonStyle(NotchTextButtonStyle())
                .lineLimit(1)
                .truncationMode(.tail)
                .help(isShowingCurrentMonth ? "This month" : "Back to this month")

            Spacer(minLength: 0)

            if case .unavailable(let message) = model.calendarStatus {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(NotchTheme.Font.iconSmall)
                    .foregroundStyle(NotchTheme.warning)
                    .help(message)
            }

            Button {
                moveMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(NotchIconButtonStyle(size: NotchTheme.Size.smallControl, font: NotchTheme.Font.iconSmall))
            .help("Previous month")
            .accessibilityLabel("Previous month")

            Button {
                moveMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(NotchIconButtonStyle(size: NotchTheme.Size.smallControl, font: NotchTheme.Font.iconSmall))
            .help("Next month")
            .accessibilityLabel("Next month")
        }
    }

    private var weekdayRow: some View {
        LazyVGrid(columns: columns, spacing: 0) {
            ForEach(weekdays.indices, id: \.self) { index in
                Text(weekdays[index])
                    .font(NotchTheme.Font.label)
                    .foregroundStyle(NotchTheme.textTertiary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// Keyed on the month so a month change cross fades the days instead of
    /// moving them around. The frame above keeps the height fixed meanwhile.
    private var grid: some View {
        let dates = CalendarMonthLayout.paddedDates(in: displayedMonth.value, calendar: calendar)
        return LazyVGrid(columns: columns, spacing: 0) {
            ForEach(dates.indices, id: \.self) { index in
                dayCell(dates[index])
            }
        }
        .id(displayedMonth.value)
        .transition(.opacity)
        .animation(NotchTheme.quick, value: displayedMonth.value)
    }

    @ViewBuilder
    private func dayCell(_ date: Date?) -> some View {
        if let date {
            let isToday = calendar.isDateInToday(date)
            let hasEvent = model.eventDays.contains(calendar.startOfDay(for: date))
                || (model.nextEvent.map { calendar.isDate(date, inSameDayAs: $0.start) } ?? false)

            ZStack {
                if isToday {
                    Circle()
                        .fill(NotchTheme.accent)
                        .frame(width: NotchTheme.Size.dayCell, height: NotchTheme.Size.dayCell)
                }
                Text(String(calendar.component(.day, from: date)))
                    .font(NotchTheme.Font.number)
                    .foregroundStyle(isToday ? NotchTheme.surface : NotchTheme.textPrimary)
                if hasEvent {
                    Circle()
                        .fill(isToday ? NotchTheme.surface : NotchTheme.success)
                        .frame(width: NotchTheme.Spacing.s1 - 1, height: NotchTheme.Spacing.s1 - 1)
                        .offset(y: NotchTheme.Size.dayCell / 2 - 2)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: NotchTheme.Size.dayCell)
            .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        } else {
            Color.clear
                .frame(height: NotchTheme.Size.dayCell)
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
/// Sits under the activities in the middle column of the open notch.
struct CalendarRow: View {
    @ObservedObject var model: NotchViewModel

    /// The clock the relative time is computed from. Ticks every 30 seconds so
    /// "in 12 min" keeps up without redrawing the notch every second.
    /// (Local stands in for @State, see Theme/NotchTheme.swift.)
    @StateObject private var now = Local(Date())

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(NotchTheme.spring, value: model.nextEvent)
        .animation(NotchTheme.spring, value: model.calendarStatus)
        // Swift note: `.task(id:)` runs this async block when the view appears
        // and starts it again whenever `id` changes, cancelling the old run.
        // Keying it on the event means a new event gets a fresh clock at once.
        .task(id: model.nextEvent) {
            now.value = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: NotchTheme.Timing.calendarTickSeconds * 1_000_000_000)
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

    /// The user's own calendar colour, which has no theme entry by design.
    private func calendarColor(for event: CalendarEvent) -> Color {
        guard let components = event.calendarColor else { return NotchTheme.textSecondary }
        return Color(red: components.red, green: components.green, blue: components.blue)
    }
}
