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
/// - A finished activity is announced as `model.alert` for `alertDuration`,
///   stays in the list for the request's timeout (default `finishedDuration`)
///   and is then removed.
/// - The list is sorted running first (newest update first), then finished
///   (most recently ended first), and capped at `maxActivities` by dropping
///   the oldest finished ones.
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
            updatedAt: now
        )
        // Re-pushing something that is still running is a bigger update, not
        // a restart, so the elapsed time stays honest.
        if let existing, existing.isRunning {
            activity.startedAt = existing.startedAt
        }

        cancelRemoval(of: id)
        replace(activity)
        NotchLog.debug(log, "push \(id) \"\(title)\" progress=\(describe(activity.progress))")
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
        if state == .succeeded, activity.progress != nil { activity.progress = 100 }
        activity.state = state
        activity.updatedAt = now
        activity.endedAt = now

        replace(activity)
        announce(activity)
        scheduleRemoval(of: activity.id, after: request.timeout ?? finishedDuration)
        if request.sound == true { playSound(for: state) }

        NotchLog.debug(log, "\(verb) \(activity.id) \"\(activity.title)\"")
        return .success(id: activity.id, activities: model.activities)
    }

    private func remove(_ request: Request) -> Response {
        guard let id = request.id else { return .failure("remove needs an id") }
        guard model.activities.contains(where: { $0.id == id }) else {
            return .failure("no activity with id \(id)", id: id)
        }
        cancelRemoval(of: id)
        model.activities.removeAll { $0.id == id }
        if model.alert?.id == id { clearAlert() }
        NotchLog.debug(log, "remove \(id)")
        return .success(id: id, activities: model.activities)
    }

    private func clear() -> Response {
        for task in removalTasks.values { task.cancel() }
        removalTasks.removeAll()
        model.activities.removeAll()
        clearAlert()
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

    /// Running first by last update, then finished by end time, capped at
    /// `maxActivities` by dropping the oldest finished ones.
    static func ordered(_ activities: [Activity]) -> [Activity] {
        let running = activities.filter(\.isRunning).sorted { $0.updatedAt > $1.updatedAt }
        var finished = activities.filter(\.isFinished).sorted { ($0.endedAt ?? .distantPast) > ($1.endedAt ?? .distantPast) }
        let room = max(0, maxActivities - running.count)
        if finished.count > room {
            finished.removeLast(finished.count - room)
        }
        return running + finished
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
        return nil
    }

    private func playSound(for state: ActivityState) {
        guard playsSounds else { return }
        let name = state == .succeeded ? "Glass" : "Basso"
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
