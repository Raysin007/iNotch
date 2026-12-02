import Foundation

/// A calendar event reduced to plain values. The service builds one of these
/// from each EKEvent so the picking and formatting below can be tested without
/// EventKit, which needs a bundle and a permission prompt.
struct CalendarCandidate: Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    /// True when the current user turned the invitation down.
    var isDeclined: Bool
    var location: String?
    var notes: String?
    var url: URL?
    var calendarColor: CalendarEvent.ColorComponents?

    /// Swift note: parameters with `= nil` or `= false` are optional at the
    /// call site, so tests can build a candidate from just id, title and times.
    init(
        id: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        isDeclined: Bool = false,
        location: String? = nil,
        notes: String? = nil,
        url: URL? = nil,
        calendarColor: CalendarEvent.ColorComponents? = nil
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.isDeclined = isDeclined
        self.location = location
        self.notes = notes
        self.url = url
        self.calendarColor = calendarColor
    }

    /// The model value the view shows, with the join link already found.
    var calendarEvent: CalendarEvent {
        CalendarEvent(
            id: id,
            title: title,
            start: start,
            end: end,
            isAllDay: isAllDay,
            location: location,
            joinURL: MeetingLinkDetector.joinURL(url: url, location: location, notes: notes),
            calendarColor: calendarColor
        )
    }
}

/// Decides which event is "the next one". Pure functions over plain values.
enum CalendarSelection {
    /// Drops declined and already ended events, then returns the soonest timed
    /// event. An all day event is shown only when no timed event is left.
    static func next(from candidates: [CalendarCandidate], now: Date = Date()) -> CalendarCandidate? {
        let live = candidates
            .filter { !$0.isDeclined && $0.end > now }
            .sorted { $0.start < $1.start }

        if let timed = live.first(where: { !$0.isAllDay }) {
            return timed
        }
        return live.first
    }
}

/// The short time label next to the event title.
enum CalendarTimeText {
    /// "all day", "now", "in 12 min" or "at 14:30". The hour format follows the
    /// locale, so US users see "at 2:30 PM". `locale` and `timeZone` are
    /// parameters only so tests get a stable string on any machine.
    static func text(
        start: Date,
        isAllDay: Bool,
        now: Date = Date(),
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        if isAllDay { return "all day" }
        let remaining = start.timeIntervalSince(now)
        if remaining <= 0 { return "now" }
        if remaining < 3600 {
            // Round up so an event 30 seconds away reads "in 1 min", not "in 0 min".
            let minutes = Int((remaining / 60).rounded(.up))
            return "in \(minutes) min"
        }
        let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone)
        return "at \(start.formatted(style))"
    }

    static func text(for event: CalendarEvent, now: Date = Date()) -> String {
        text(start: event.start, isAllDay: event.isAllDay, now: now)
    }
}
