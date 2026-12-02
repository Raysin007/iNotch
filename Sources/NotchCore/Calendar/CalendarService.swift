import AppKit
import EventKit
import Foundation

/// Asks for calendar access and keeps `nextEvent` in the model current.
///
/// Calendar access only works from an app bundle whose Info.plist carries the
/// `NSCalendarsFullAccessUsageDescription` key (research note 5). Under
/// `swift run` there is no bundle, so this service does not even create an
/// EKEventStore in that case: it marks the feature unavailable and says how to
/// build the bundle.
@MainActor
final class CalendarService {
    let model: NotchViewModel

    /// Swift note: `private` members are visible only inside this type. The
    /// store is optional because it exists only once access has been requested.
    private var store: EKEventStore?
    private var startupTask: Task<Void, Never>?
    private var refreshLoop: Task<Void, Never>?
    private var changeObserver: NSObjectProtocol?
    private var hasRefreshed = false

    /// How often the next event is recomputed, so the switch to the following
    /// event happens even when no calendar changes.
    private let refreshSeconds: UInt64 = 60
    /// Events are looked up this far ahead.
    private let lookAheadSeconds: TimeInterval = 24 * 60 * 60

    private static let usageDescriptionKey = "NSCalendarsFullAccessUsageDescription"
    private static let bundleHint = "Calendar needs the app bundle. Run Scripts/bundle.sh and open dist/iNotch.app"
    private static let deniedHint = "Allow iNotch to read your calendar in System Settings > Privacy & Security > Calendars"

    init(model: NotchViewModel) {
        self.model = model
    }

    func start() {
        guard Bundle.main.object(forInfoDictionaryKey: Self.usageDescriptionKey) != nil else {
            model.calendarStatus = .unavailable(Self.bundleHint)
            NotchLog.debug("calendar", "status: unavailable, no \(Self.usageDescriptionKey) in the bundle (running outside dist/iNotch.app)")
            return
        }

        let store = EKEventStore()
        self.store = store

        // Swift note: `Task { }` starts asynchronous work. `@MainActor in`
        // keeps that work on the main thread, where the model must be touched.
        startupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let granted: Bool
            do {
                granted = try await store.requestFullAccessToEvents()
            } catch {
                NotchLog.error("calendar", "access request failed: \(error.localizedDescription)")
                self.model.calendarStatus = .unavailable(Self.deniedHint)
                return
            }
            guard !Task.isCancelled else { return }

            guard granted else {
                NotchLog.debug("calendar", "status: unavailable, access denied")
                self.model.calendarStatus = .unavailable(Self.deniedHint)
                return
            }

            NotchLog.debug("calendar", "status: active, full access granted")
            self.model.calendarStatus = .active
            self.refresh()
            self.observeChanges(on: store)
            self.startRefreshLoop()
        }
    }

    func stop() {
        startupTask?.cancel()
        startupTask = nil
        refreshLoop?.cancel()
        refreshLoop = nil
        if let changeObserver {
            NotificationCenter.default.removeObserver(changeObserver)
        }
        changeObserver = nil
    }

    // MARK: - Refresh

    private func startRefreshLoop() {
        refreshLoop?.cancel()
        refreshLoop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let seconds = self?.refreshSeconds else { return }
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.refresh()
            }
        }
    }

    /// The store posts this whenever any calendar changes, for example when a
    /// new invitation arrives.
    private func observeChanges(on store: EKEventStore) {
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    /// Reads the next 24 hours and puts the best event in the model.
    private func refresh() {
        guard let store else { return }
        let now = Date()
        let predicate = store.predicateForEvents(
            withStart: now,
            end: now.addingTimeInterval(lookAheadSeconds),
            calendars: nil
        )
        let candidates = store.events(matching: predicate).map(Self.candidate(from:))
        let next = CalendarSelection.next(from: candidates, now: now)?.calendarEvent

        // Log the first result always, and later ones only when they change,
        // so the log shows what happened without repeating every minute.
        let changed = next != model.nextEvent
        if changed || !hasRefreshed {
            if let next {
                NotchLog.debug("calendar", "next event: \(next.title), has join link: \(next.joinURL != nil), \(candidates.count) event(s) in the next 24 hours")
            } else {
                NotchLog.debug("calendar", "no events in the next 24 hours (\(candidates.count) fetched, none left after filtering)")
            }
        }
        hasRefreshed = true
        if changed {
            model.nextEvent = next
        }
        refreshEventDays(in: store, around: now)
    }

    /// Marks the days that have at least one event the user has not declined,
    /// from the start of last month to the end of the month after next. That
    /// covers everything the month grid can show with two clicks.
    private func refreshEventDays(in store: EKEventStore, around now: Date) {
        let calendar = Calendar.current
        guard
            let thisMonth = calendar.dateInterval(of: .month, for: now),
            let start = calendar.date(byAdding: .month, value: -1, to: thisMonth.start),
            let end = calendar.date(byAdding: .month, value: 3, to: thisMonth.start)
        else { return }

        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let days = Set(
            store.events(matching: predicate)
                .filter { !Self.candidate(from: $0).isDeclined }
                .map { calendar.startOfDay(for: $0.startDate) }
        )
        if days != model.eventDays {
            NotchLog.debug("calendar", "\(days.count) day(s) with events between \(start.formatted(date: .abbreviated, time: .omitted)) and \(end.formatted(date: .abbreviated, time: .omitted))")
            model.eventDays = days
        }
    }

    // MARK: - Mapping

    /// Reduces an EKEvent to plain values so the selection logic stays testable.
    private static func candidate(from event: EKEvent) -> CalendarCandidate {
        let declined = event.attendees?.contains { attendee in
            attendee.isCurrentUser && attendee.participantStatus == .declined
        } ?? false

        return CalendarCandidate(
            id: event.eventIdentifier ?? UUID().uuidString,
            title: event.title ?? "Untitled event",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            isDeclined: declined,
            location: event.location,
            notes: event.notes,
            url: event.url,
            calendarColor: colorComponents(of: event.calendar)
        )
    }

    /// The calendar's colour as sRGB numbers. Calendar colours arrive in
    /// whatever colour space the account used, so convert before reading.
    private static func colorComponents(of calendar: EKCalendar?) -> CalendarEvent.ColorComponents? {
        guard let color = calendar?.color?.usingColorSpace(.sRGB) else { return nil }
        return CalendarEvent.ColorComponents(
            red: Double(color.redComponent),
            green: Double(color.greenComponent),
            blue: Double(color.blueComponent)
        )
    }
}
