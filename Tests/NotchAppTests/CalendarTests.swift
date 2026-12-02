import Foundation
import Testing
@testable import NotchCore

// Swift note: swift-testing groups tests in a `@Suite` struct and marks each
// test with `@Test`. `#expect` records a failure without stopping the test.

@Suite("Meeting link detector")
struct MeetingLinkDetectorTests {
    @Test("finds links on every supported host")
    func supportedHosts() {
        let cases: [(String, String)] = [
            ("Join here: https://zoom.us/j/123456789?pwd=abc", "https://zoom.us/j/123456789?pwd=abc"),
            ("https://acme.zoom.us/my/alice", "https://acme.zoom.us/my/alice"),
            ("Google Meet: https://meet.google.com/abc-defg-hij", "https://meet.google.com/abc-defg-hij"),
            ("https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=%7b%7d", "https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc%40thread.v2/0?context=%7b%7d"),
            ("Call: https://teams.live.com/meet/9876543210", "https://teams.live.com/meet/9876543210"),
            ("https://acme.webex.com/acme/j.php?MTID=m1234", "https://acme.webex.com/acme/j.php?MTID=m1234"),
            ("https://whereby.com/alice-room", "https://whereby.com/alice-room"),
            ("https://around.co/r/standup", "https://around.co/r/standup"),
            ("https://meet.jit.si/TeamSync", "https://meet.jit.si/TeamSync"),
            ("https://facetime.apple.com/join#v=1&p=abc&k=def", "https://facetime.apple.com/join#v=1&p=abc&k=def"),
        ]
        for (text, expected) in cases {
            #expect(MeetingLinkDetector.firstLink(in: text)?.absoluteString == expected, "input: \(text)")
        }
    }

    @Test("ignores a plain https link that is not a meeting")
    func plainLink() {
        #expect(MeetingLinkDetector.firstLink(in: "Agenda: https://example.com/notes/42") == nil)
        #expect(MeetingLinkDetector.firstLink(in: "https://zoom.us/pricing") == nil)
        #expect(MeetingLinkDetector.firstLink(in: "https://notzoom.us/j/123") == nil)
    }

    @Test("returns nil for text with no link, empty text and nil")
    func noLink() {
        #expect(MeetingLinkDetector.firstLink(in: "Room 4B, second floor") == nil)
        #expect(MeetingLinkDetector.firstLink(in: "") == nil)
        #expect(MeetingLinkDetector.firstLink(in: nil) == nil)
    }

    @Test("a zoommtg scheme link does not count, the https link next to it does")
    func zoommtgLink() {
        let onlyScheme = "Open in app: zoommtg://zoom.us/join?confno=123456789"
        #expect(MeetingLinkDetector.firstLink(in: onlyScheme) == nil)

        let both = "zoommtg://zoom.us/join?confno=123456789 or in a browser https://zoom.us/j/123456789."
        #expect(MeetingLinkDetector.firstLink(in: both)?.absoluteString == "https://zoom.us/j/123456789")
    }

    @Test("trailing punctuation and brackets are not part of the link")
    func trailingPunctuation() {
        #expect(MeetingLinkDetector.firstLink(in: "(https://meet.google.com/abc-defg-hij)")?.absoluteString == "https://meet.google.com/abc-defg-hij")
        #expect(MeetingLinkDetector.firstLink(in: "Join https://meet.google.com/abc-defg-hij, then mute.")?.absoluteString == "https://meet.google.com/abc-defg-hij")
    }

    @Test("event URL is checked first, then location, then notes")
    func searchOrder() {
        let meet = URL(string: "https://meet.google.com/aaa-bbbb-ccc")!
        let fromURL = MeetingLinkDetector.joinURL(url: meet, location: "https://zoom.us/j/1", notes: "https://zoom.us/j/2")
        #expect(fromURL == meet)

        let ticket = URL(string: "https://example.com/ticket/7")!
        let fromLocation = MeetingLinkDetector.joinURL(url: ticket, location: "https://zoom.us/j/1", notes: "https://zoom.us/j/2")
        #expect(fromLocation?.absoluteString == "https://zoom.us/j/1")

        let fromNotes = MeetingLinkDetector.joinURL(url: nil, location: "Room 2", notes: "Dial in https://zoom.us/j/2")
        #expect(fromNotes?.absoluteString == "https://zoom.us/j/2")

        #expect(MeetingLinkDetector.joinURL(url: ticket, location: "Room 2", notes: nil) == nil)
    }
}

@Suite("Calendar selection")
struct CalendarSelectionTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func candidate(_ id: String, startIn start: TimeInterval, length: TimeInterval = 1800, allDay: Bool = false, declined: Bool = false) -> CalendarCandidate {
        CalendarCandidate(
            id: id,
            title: id,
            start: now.addingTimeInterval(start),
            end: now.addingTimeInterval(start + length),
            isAllDay: allDay,
            isDeclined: declined
        )
    }

    @Test("picks the soonest timed event")
    func soonest() {
        let later = candidate("later", startIn: 7200)
        let soon = candidate("soon", startIn: 600)
        #expect(CalendarSelection.next(from: [later, soon], now: now)?.id == "soon")
    }

    @Test("prefers a timed event over an all day one that started earlier")
    func preferTimed() {
        let allDay = candidate("allday", startIn: -3600, length: 86400, allDay: true)
        let timed = candidate("timed", startIn: 7200)
        #expect(CalendarSelection.next(from: [allDay, timed], now: now)?.id == "timed")
    }

    @Test("falls back to an all day event when nothing timed is left")
    func allDayFallback() {
        let allDay = candidate("allday", startIn: -3600, length: 86400, allDay: true)
        let ended = candidate("ended", startIn: -7200, length: 1800)
        #expect(CalendarSelection.next(from: [ended, allDay], now: now)?.id == "allday")
    }

    @Test("skips ended and declined events")
    func skipEndedAndDeclined() {
        let ended = candidate("ended", startIn: -3600, length: 1800)
        let declined = candidate("declined", startIn: 300, declined: true)
        let ok = candidate("ok", startIn: 900)
        #expect(CalendarSelection.next(from: [ended, declined, ok], now: now)?.id == "ok")
        #expect(CalendarSelection.next(from: [ended, declined], now: now) == nil)
        #expect(CalendarSelection.next(from: [], now: now) == nil)
    }

    @Test("an event that has started but not ended is still the next one")
    func inProgress() {
        let running = candidate("running", startIn: -600, length: 1800)
        let upcoming = candidate("upcoming", startIn: 3600)
        #expect(CalendarSelection.next(from: [upcoming, running], now: now)?.id == "running")
    }

    @Test("the model event carries the join link found in the notes")
    func joinLinkMapped() {
        var withNotes = candidate("notes", startIn: 600)
        withNotes.notes = "Bridge: https://meet.google.com/xyz-abcd-efg"
        let event = withNotes.calendarEvent
        #expect(event.joinURL?.absoluteString == "https://meet.google.com/xyz-abcd-efg")
        #expect(event.id == "notes")
        #expect(event.isAllDay == false)
    }
}

@Suite("Calendar month layout")
struct CalendarMonthLayoutTests {
    @Test("aligns a month to a Monday-first week and pads a six-week month")
    func mondayFirstSixWeekMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        let month = calendar.date(from: DateComponents(year: 2020, month: 8, day: 1))!

        let dates = CalendarMonthLayout.dates(in: month, calendar: calendar)

        #expect(dates.count == 42)
        #expect(dates.prefix(5).allSatisfy { $0 == nil })
        #expect(dates[5].map { calendar.component(.day, from: $0) } == 1)
        #expect(dates[35].map { calendar.component(.day, from: $0) } == 31)
        #expect(dates.suffix(6).allSatisfy { $0 == nil })
    }

    @Test("does not add blank cells when the month exactly fills whole weeks")
    func exactWeeks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 2
        let month = calendar.date(from: DateComponents(year: 2021, month: 2, day: 1))!

        let dates = CalendarMonthLayout.dates(in: month, calendar: calendar)

        #expect(dates.count == 28)
        #expect(dates.compactMap { $0 }.count == 28)
        #expect(dates[0].map { calendar.component(.day, from: $0) } == 1)
        #expect(dates[27].map { calendar.component(.day, from: $0) } == 28)
    }
}

@Suite("Calendar time text")
struct CalendarTimeTextTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let gb = Locale(identifier: "en_GB")
    let us = Locale(identifier: "en_US")

    @Test("all day events say so")
    func allDay() {
        #expect(CalendarTimeText.text(start: now.addingTimeInterval(600), isAllDay: true, now: now, locale: gb) == "all day")
    }

    @Test("a started event reads now")
    func started() {
        #expect(CalendarTimeText.text(start: now, isAllDay: false, now: now, locale: gb) == "now")
        #expect(CalendarTimeText.text(start: now.addingTimeInterval(-300), isAllDay: false, now: now, locale: gb) == "now")
    }

    @Test("under an hour counts minutes, rounding up")
    func minutes() {
        #expect(CalendarTimeText.text(start: now.addingTimeInterval(12 * 60), isAllDay: false, now: now, locale: gb) == "in 12 min")
        #expect(CalendarTimeText.text(start: now.addingTimeInterval(30), isAllDay: false, now: now, locale: gb) == "in 1 min")
        #expect(CalendarTimeText.text(start: now.addingTimeInterval(59 * 60 + 30), isAllDay: false, now: now, locale: gb) == "in 60 min")
    }

    @Test("an hour or more shows the clock time in the locale's format")
    func clockTime() {
        let london = TimeZone(identifier: "Europe/London")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = london
        let start = calendar.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 14, minute: 30))!
        let earlier = start.addingTimeInterval(-3 * 3600)

        let gbText = CalendarTimeText.text(start: start, isAllDay: false, now: earlier, locale: gb, timeZone: london)
        #expect(gbText == "at 14:30")

        // Newer ICU puts a narrow no-break space before PM, so match the pieces.
        let usText = CalendarTimeText.text(start: start, isAllDay: false, now: earlier, locale: us, timeZone: london)
        #expect(usText.hasPrefix("at 2:30"))
        #expect(usText.hasSuffix("PM"))
    }

    @Test("exactly one hour away switches from minutes to the clock")
    func boundary() {
        let london = TimeZone(identifier: "Europe/London")!
        let oneHour = CalendarTimeText.text(start: now.addingTimeInterval(3600), isAllDay: false, now: now, locale: gb, timeZone: london)
        #expect(oneHour.hasPrefix("at "))
        let justUnder = CalendarTimeText.text(start: now.addingTimeInterval(3599), isAllDay: false, now: now, locale: gb, timeZone: london)
        #expect(justUnder == "in 60 min")
    }
}
