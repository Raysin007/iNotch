import AppKit
import Foundation
import NotchProtocol

/// Owns the list of live activities in the view model. Applies requests from
/// the socket server and the URL scheme, announces finished activities in a
/// banner for a few seconds, and removes old finished ones.
///
/// Rules, in one place:
/// - `push` creates an activity, or replaces the one with the same id. A
///   running activity that is pushed again keeps its original start time.
/// - `update` changes only the fields the request carries.
/// - `done` and `fail` finish an activity. With an id, that one. Without an
///   id, the most recently updated running one. If nothing is running, a new
///   activity is created already finished, so `notch done "Build finished"`
///   works on its own.
/// - `wait` marks an activity as waiting for the user. It is announced like
///   a finished one but stays live, so the compact pill keeps showing it with
///   a pulse until a `push` or `update` with its id puts it back to running.
/// - A `push` with a `duration` is a timer. The store ticks once a second,
///   fills in the progress from the time left, and finishes it on its own.
/// - A finished activity is announced as `model.alert` for `alertDuration`,
///   stays in the list for the request's timeout (default `finishedDuration`)
///   and is then removed.
/// - The list is sorted waiting first, then running (newest update first),
///   then finished (most recently ended first), and capped at `maxActivities`
///   by dropping the oldest finished ones.
///
/// Swift note: `@MainActor` means every method runs on the main thread, the
/// same one SwiftUI reads the model on, so there are no data races to think
/// about. Callers on other threads hop over with `Task { @MainActor in ... }`.
@MainActor
final class ActivityStore {
    let model: NotchViewModel

    /// How long a finished activity is announced below the notch.
    let alertDuration: TimeInterval
    /// How long a finished activity stays in the list when the request gives
    /// no timeout of its own.
    let finishedDuration: TimeInterval
    /// Tests turn this off so they do not beep.
    var playsSounds = true
    /// Where the store reads the time. Tests swap in a fixed clock so the
    /// order of activities does not depend on how fast the test runs.
    var clock: () -> Date = { Date() }

    static let maxActivities = 20

    /// The store the app is using right now, so views that only hold the view
    /// model can still send a remove or clear through the same code path.
    /// Swift note: `weak` means this reference does not keep the store alive;
    /// it becomes nil when the owner lets go of the store.
    static weak var current: ActivityStore?

    private var alertTask: Task<Void, Never>?
    private var removalTasks: [String: Task<Void, Never>] = [:]
    /// Ticks once a second while a timer is running. Nil otherwise.
    private var timerTask: Task<Void, Never>?
    /// Timers whose `push` asked for a sound when they end.
    private var soundWhenTimerEnds: Set<String> = []
    private let log = "activities"

    init(
        model: NotchViewModel,
        alertDuration: TimeInterval = NotchTheme.Timing.alertSeconds,
        finishedDuration: TimeInterval = NotchTheme.Timing.finishedActivitySeconds
    ) {
        self.model = model
        self.alertDuration = alertDuration
        self.finishedDuration = finishedDuration
        ActivityStore.current = self
    }

    // MARK: - Applying requests

    /// Applies one request and returns the response to send back.
    @discardableResult
    func apply(_ request: Request) -> Response {
        switch request.command {
        case .push: return push(request)
        case .update: return update(request)
        case .done: return finish(request, state: .succeeded)
        case .fail: return finish(request, state: .failed)
        case .wait: return wait(request)
        case .remove: return remove(request)
        case .clear: return clear()
        case .list: return .success(activities: model.activities)
        case .ping: return .success()
        }
    }

    private func push(_ request: Request) -> Response {
        guard let title = request.title else { return .failure("push needs a title") }
        if let problem = ActivityLimits.titleProblem(title) { return .failure(problem) }
        if let problem = validateText(request) { return .failure(problem) }

        let id = request.id ?? ActivityLimits.randomID()
        if let problem = ActivityLimits.idProblem(id) { return .failure(problem, id: id) }

        let now = clock()
        let existing = model.activities.first { $0.id == id }
        var activity = Activity(
            id: id,
            title: title,
            subtitle: request.subtitle,
            progress: request.progress,
            state: .running,
            icon: request.icon,
            source: request.source ?? existing?.source ?? "cli",
            startedAt: now,
            updatedAt: now,
            url: request.url.flatMap(ActivityLimits.url(from:)) ?? existing?.url
        )
        // Re-pushing something that is still running is a bigger update, not
        // a restart, so the elapsed time stays honest. A timer is the
        // exception: pushing it again restarts the countdown.
        if let existing, existing.isRunning, request.duration == nil {
            activity.startedAt = existing.startedAt
        }
        if let duration = request.duration {
            activity.endsAt = now.addingTimeInterval(duration)
            activity.progress = 0
            if activity.icon == nil { activity.icon = "timer" }
        }
        if request.sound == true, activity.isTimer {
            soundWhenTimerEnds.insert(id)
        } else {
            soundWhenTimerEnds.remove(id)
        }

        cancelRemoval(of: id)
        replace(activity)
        syncTimerTicking()
        NotchLog.debug(log, "push \(id) \"\(title)\" progress=\(describe(activity.progress))\(activity.isTimer ? " timer" : "")")
        return .success(id: id, activities: model.activities)
    }

    private func update(_ request: Request) -> Response {
        guard let id = request.id else { return .failure("update needs an id") }
        guard var activity = model.activities.first(where: { $0.id == id }) else {
            return .failure("no activity with id \(id)", id: id)
        }
        if let title = request.title, let problem = ActivityLimits.titleProblem(title) {
            return .failure(problem, id: id)
        }
        if let problem = validateText(request) { return .failure(problem, id: id) }

        if let title = request.title { activity.title = title }
        if let subtitle = request.subtitle { activity.subtitle = subtitle }
        if let progress = request.progress { activity.progress = Activity.clampProgress(progress) }
        if let icon = request.icon { activity.icon = icon }
        if let source = request.source { activity.source = source }
        if let url = request.url { activity.url = ActivityLimits.url(from: url) }
        // Any news from the script means it is no longer waiting on the user.
        if activity.isWaiting { activity.state = .running }
        activity.updatedAt = clock()

        replace(activity)
        NotchLog.debug(log, "update \(id) progress=\(describe(activity.progress))")
        return .success(id: id, activities: model.activities)
    }

    private func finish(_ request: Request, state: ActivityState) -> Response {
        let verb = state == .succeeded ? "done" : "fail"
        if let title = request.title, let problem = ActivityLimits.titleProblem(title) {
            return .failure(problem, id: request.id)
        }
        if let problem = validateText(request) { return .failure(problem, id: request.id) }
        if let id = request.id, let problem = ActivityLimits.idProblem(id) {
            return .failure(problem, id: id)
        }

        let now = clock()
        var activity: Activity
        if let id = request.id, let found = model.activities.first(where: { $0.id == id }) {
            activity = found
        } else if request.id == nil, let running = model.activities.first(where: \.isRunning) {
            activity = running
        } else {
            // Nothing to finish, so announce a brand new finished activity.
            guard let title = request.title else {
                if let id = request.id {
                    return .failure("no activity with id \(id), give a title to create one", id: id)
                }
                return .failure("nothing is running, give \(verb) a title")
            }
            activity = Activity(
                id: request.id ?? ActivityLimits.randomID(),
                title: title,
                source: request.source ?? "cli",
                startedAt: now
            )
        }

        if let title = request.title { activity.title = title }
        if let subtitle = request.subtitle { activity.subtitle = subtitle }
        if let source = request.source { activity.source = source }
        if let url = request.url { activity.url = ActivityLimits.url(from: url) }
        if state == .succeeded, activity.progress != nil { activity.progress = 100 }
        activity.state = state
        activity.updatedAt = now
        activity.endedAt = now
        activity.endsAt = nil
        soundWhenTimerEnds.remove(activity.id)

        replace(activity)
        announce(activity)
        scheduleRemoval(of: activity.id, after: request.timeout ?? finishedDuration)
        if request.sound == true { playSound(for: state) }
        syncTimerTicking()

        NotchLog.debug(log, "\(verb) \(activity.id) \"\(activity.title)\"")
        return .success(id: activity.id, activities: model.activities)
    }

    /// Marks an activity as waiting for the user. With an id, that one.
    /// Without, the most recently updated running one. If nothing is running,
    /// a new waiting activity is created from the title.
    private func wait(_ request: Request) -> Response {
        if let title = request.title, let problem = ActivityLimits.titleProblem(title) {
            return .failure(problem, id: request.id)
        }
        if let problem = validateText(request) { return .failure(problem, id: request.id) }
        if let id = request.id, let problem = ActivityLimits.idProblem(id) {
            return .failure(problem, id: id)
        }

        let now = clock()
        var activity: Activity
        if let id = request.id, let found = model.activities.first(where: { $0.id == id }) {
            activity = found
        } else if request.id == nil, let running = model.activities.first(where: { $0.state == .running }) {
            activity = running
        } else {
            guard let title = request.title else {
                if let id = request.id {
                    return .failure("no activity with id \(id), give a title to create one", id: id)
                }
                return .failure("nothing is running, give wait a title")
            }
            activity = Activity(
                id: request.id ?? ActivityLimits.randomID(),
                title: title,
                source: request.source ?? "cli",
                startedAt: now
            )
        }

        if let title = request.title { activity.title = title }
        if let subtitle = request.subtitle { activity.subtitle = subtitle }
        if let source = request.source { activity.source = source }
        if let url = request.url { activity.url = ActivityLimits.url(from: url) }
        activity.state = .waiting
        activity.updatedAt = now
        activity.endedAt = nil

        cancelRemoval(of: activity.id)
        replace(activity)
        announce(activity)
        if request.sound == true { playSound(for: .waiting) }

        NotchLog.debug(log, "wait \(activity.id) \"\(activity.title)\"")
        return .success(id: activity.id, activities: model.activities)
    }

    /// Opens the link behind an activity, if it has one. Called by the views
    /// when the user clicks a row or the banner.
    func open(_ activity: Activity) {
        guard let url = activity.url else { return }
        NotchLog.debug(log, "open \(activity.id) -> \(url.absoluteString)")
        // A finished download is shown in Finder rather than opened, so a
        // click never runs an installer or a script by surprise.
        if activity.source == DownloadsWatcher.source, url.isFileURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func remove(_ request: Request) -> Response {
        guard let id = request.id else { return .failure("remove needs an id") }
        guard model.activities.contains(where: { $0.id == id }) else {
            return .failure("no activity with id \(id)", id: id)
        }
        cancelRemoval(of: id)
        soundWhenTimerEnds.remove(id)
        model.activities.removeAll { $0.id == id }
        if model.alert?.id == id { clearAlert() }
        syncTimerTicking()
        NotchLog.debug(log, "remove \(id)")
        return .success(id: id, activities: model.activities)
    }

    private func clear() -> Response {
        for task in removalTasks.values { task.cancel() }
        removalTasks.removeAll()
        soundWhenTimerEnds.removeAll()
        model.activities.removeAll()
        clearAlert()
        syncTimerTicking()
        NotchLog.debug(log, "clear")
        return .success(activities: model.activities)
    }

    // MARK: - List upkeep

    /// Puts `activity` in the list in place of any older copy, then sorts and caps.
    private func replace(_ activity: Activity) {
        var list = model.activities.filter { $0.id != activity.id }
        list.append(activity)
        model.activities = ActivityStore.ordered(list)
    }

    /// Waiting first, then running, both by last update; then finished by end
    /// time; capped at `maxActivities` by dropping the oldest finished ones.
    static func ordered(_ activities: [Activity]) -> [Activity] {
        let waiting = activities.filter(\.isWaiting).sorted { $0.updatedAt > $1.updatedAt }
        let running = activities.filter { $0.state == .running }.sorted { $0.updatedAt > $1.updatedAt }
        var finished = activities.filter(\.isFinished).sorted { ($0.endedAt ?? .distantPast) > ($1.endedAt ?? .distantPast) }
        let room = max(0, maxActivities - running.count)
        if finished.count > room {
            finished.removeLast(finished.count - room)
        }
        return waiting + running + finished
    }

    // MARK: - Timers

    /// Starts the once a second tick while any timer runs, stops it otherwise.
    private func syncTimerTicking() {
        let hasTimer = model.activities.contains { $0.isTimer && $0.isRunning }
        if hasTimer, timerTask == nil {
            timerTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.tickTimers()
                }
            }
        } else if !hasTimer, let task = timerTask {
            task.cancel()
            timerTask = nil
        }
    }

    /// Moves every running timer forward: progress from the time left, and
    /// done when the time is up. Internal so tests can call it with their own
    /// clock instead of waiting a real second.
    func tickTimers() {
        let now = clock()
        for activity in model.activities where activity.isTimer && activity.isRunning {
            guard let endsAt = activity.endsAt else { continue }
            let total = endsAt.timeIntervalSince(activity.startedAt)
            if now >= endsAt {
                let sound = soundWhenTimerEnds.contains(activity.id)
                apply(Request(command: .done, id: activity.id, subtitle: "Time is up", sound: sound ? true : nil))
                continue
            }
            var updated = activity
            let elapsed = now.timeIntervalSince(activity.startedAt)
            updated.progress = total > 0 ? Activity.clampProgress(elapsed / total * 100) : 0
            // Not an update from the client, so `updatedAt` stays put and the
            // list keeps its order.
            replace(updated)
        }
        syncTimerTicking()
    }

    // MARK: - Alert and removal timers

    private func announce(_ activity: Activity) {
        alertTask?.cancel()
        model.alert = activity
        let seconds = alertDuration
        alertTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // Only clear if nobody replaced the alert in the meantime.
            if self.model.alert == activity { self.model.alert = nil }
            self.alertTask = nil
        }
    }

    private func clearAlert() {
        alertTask?.cancel()
        alertTask = nil
        model.alert = nil
    }

    private func scheduleRemoval(of id: String, after seconds: TimeInterval) {
        cancelRemoval(of: id)
        let delay = max(0, seconds)
        removalTasks[id] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // Removing a still running activity would be a surprise: a new
            // push with this id cancels the timer, but check anyway.
            if let current = self.model.activities.first(where: { $0.id == id }), current.isFinished {
                self.model.activities.removeAll { $0.id == id }
                NotchLog.debug(self.log, "expired \(id)")
            }
            self.removalTasks[id] = nil
        }
    }

    private func cancelRemoval(of id: String) {
        removalTasks[id]?.cancel()
        removalTasks[id] = nil
    }

    // MARK: - Helpers

    private func validateText(_ request: Request) -> String? {
        if let subtitle = request.subtitle, subtitle.count > ActivityLimits.maxSubtitleLength {
            return "subtitle must be at most \(ActivityLimits.maxSubtitleLength) characters"
        }
        if let progress = request.progress, !progress.isFinite {
            return "progress must be a number from 0 to 100"
        }
        if let timeout = request.timeout, !timeout.isFinite || timeout < 0 {
            return "timeout must be zero or more seconds"
        }
        if let url = request.url, let problem = ActivityLimits.urlProblem(url) {
            return problem
        }
        if let duration = request.duration, let problem = ActivityLimits.durationProblem(duration) {
            return problem
        }
        return nil
    }

    private func playSound(for state: ActivityState) {
        guard playsSounds else { return }
        let name: String
        switch state {
        case .succeeded: name = "Glass"
        case .failed: name = "Basso"
        case .waiting, .running: name = "Ping"
        }
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.play()
        } else {
            NotchLog.error(log, "system sound \(name) not found")
        }
    }

    private func describe(_ progress: Double?) -> String {
        progress.map { String(Int($0)) } ?? "nil"
    }
}
