import Foundation
import NotchProtocol
import Testing
@testable import NotchCore

/// The store is @MainActor, so the whole suite runs there too.
@Suite("Activity store")
@MainActor
struct ActivityStoreTests {
    /// A store with sounds off, a long alert and removal time so no timer
    /// fires during a test, and a clock the test moves by hand.
    private func makeStore() -> (ActivityStore, NotchViewModel, Clock) {
        let model = NotchViewModel()
        let store = ActivityStore(model: model, alertDuration: 3600, finishedDuration: 3600)
        store.playsSounds = false
        let clock = Clock()
        store.clock = { clock.now }
        return (store, model, clock)
    }

    final class Clock {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        func tick(_ seconds: TimeInterval = 1) { now = now.addingTimeInterval(seconds) }
    }

    @Test("push creates a running activity and returns its id")
    func push() {
        let (store, model, _) = makeStore()
        let response = store.apply(Request(command: .push, id: "deploy", title: "Deploying", progress: 40, source: "ci"))
        #expect(response.ok)
        #expect(response.id == "deploy")
        #expect(response.activities?.count == 1)
        let activity = model.activities[0]
        #expect(activity.title == "Deploying")
        #expect(activity.progress == 40)
        #expect(activity.state == .running)
        #expect(activity.source == "ci")
        #expect(model.presentation == .compact)
        #expect(model.compactContent == .activity(activity))
    }

    @Test("push without an id makes one up")
    func pushGeneratesID() {
        let (store, _, _) = makeStore()
        let response = store.apply(Request(command: .push, title: "Build"))
        let id = response.id ?? ""
        #expect(id.count == 8)
        #expect(ActivityLimits.isValidID(id))
    }

    @Test("push with the same id replaces and keeps the start time while running")
    func pushReplaces() {
        let (store, model, clock) = makeStore()
        store.apply(Request(command: .push, id: "a", title: "First", progress: 10))
        let started = model.activities[0].startedAt
        clock.tick(5)
        store.apply(Request(command: .push, id: "a", title: "Second"))
        #expect(model.activities.count == 1)
        #expect(model.activities[0].title == "Second")
        #expect(model.activities[0].progress == nil)
        #expect(model.activities[0].startedAt == started)
        #expect(model.activities[0].updatedAt == clock.now)

        // After it finished, a new push with the same id starts fresh.
        store.apply(Request(command: .done, id: "a"))
        clock.tick(5)
        store.apply(Request(command: .push, id: "a", title: "Third"))
        #expect(model.activities[0].startedAt == clock.now)
        #expect(model.activities[0].state == .running)
    }

    @Test("push validates title, id, subtitle and progress")
    func pushValidation() {
        let (store, model, _) = makeStore()
        #expect(store.apply(Request(command: .push)).ok == false)
        #expect(store.apply(Request(command: .push, title: "")).ok == false)
        #expect(store.apply(Request(command: .push, title: String(repeating: "x", count: 201))).ok == false)
        #expect(store.apply(Request(command: .push, id: "bad id", title: "t")).ok == false)
        #expect(store.apply(Request(command: .push, id: String(repeating: "x", count: 65), title: "t")).ok == false)
        #expect(store.apply(Request(command: .push, title: "t", subtitle: String(repeating: "s", count: 201))).ok == false)
        #expect(store.apply(Request(command: .push, title: "t", progress: .nan)).ok == false)
        #expect(model.activities.isEmpty)

        let error = store.apply(Request(command: .push, id: "bad id", title: "t")).error ?? ""
        #expect(error.contains("id"))

        // Out of range progress is clamped, not rejected.
        let clamped = store.apply(Request(command: .push, id: "c", title: "t", progress: 140))
        #expect(clamped.ok)
        #expect(model.activities[0].progress == 100)
    }

    @Test("update changes only the fields given")
    func update() {
        let (store, model, clock) = makeStore()
        store.apply(Request(command: .push, id: "a", title: "Deploying", subtitle: "staging", progress: 10, icon: "hammer"))
        clock.tick()
        let response = store.apply(Request(command: .update, id: "a", progress: 70))
        #expect(response.ok)
        let activity = model.activities[0]
        #expect(activity.progress == 70)
        #expect(activity.title == "Deploying")
        #expect(activity.subtitle == "staging")
        #expect(activity.icon == "hammer")
        #expect(activity.updatedAt == clock.now)

        store.apply(Request(command: .update, id: "a", title: "Deploying v2"))
        #expect(model.activities[0].title == "Deploying v2")
        #expect(model.activities[0].progress == 70)

        #expect(store.apply(Request(command: .update, id: "missing", progress: 1)).ok == false)
        #expect(store.apply(Request(command: .update, progress: 1)).ok == false)
    }

    @Test("done with an id finishes that activity and announces it")
    func doneWithID() {
        let (store, model, clock) = makeStore()
        store.apply(Request(command: .push, id: "a", title: "A", progress: 50))
        store.apply(Request(command: .push, id: "b", title: "B"))
        clock.tick(72)
        let response = store.apply(Request(command: .done, id: "a", title: "A is live", subtitle: "all good"))
        #expect(response.ok)
        #expect(response.id == "a")

        let finished = model.activities.first { $0.id == "a" }!
        #expect(finished.state == .succeeded)
        #expect(finished.title == "A is live")
        #expect(finished.subtitle == "all good")
        #expect(finished.progress == 100)
        #expect(finished.endedAt == clock.now)
        #expect(finished.elapsed == 72)
        #expect(model.alert == finished)
        #expect(model.presentation == .alert)

        // B is still running and is now the one the pill follows.
        #expect(model.activeActivity?.id == "b")
        #expect(model.activities.map(\.id) == ["b", "a"])
    }

    @Test("done without an id picks the most recently updated running activity")
    func doneWithoutID() {
        let (store, model, clock) = makeStore()
        store.apply(Request(command: .push, id: "old", title: "Old"))
        clock.tick()
        store.apply(Request(command: .push, id: "new", title: "New"))
        clock.tick()
        // Touching "old" makes it the most recent one.
        store.apply(Request(command: .update, id: "old", progress: 5))
        clock.tick()

        let response = store.apply(Request(command: .fail))
        #expect(response.ok)
        #expect(response.id == "old")
        #expect(model.activities.first { $0.id == "old" }?.state == .failed)
        #expect(model.activities.first { $0.id == "new" }?.state == .running)
        #expect(model.alert?.id == "old")
        #expect(model.alert?.statusText.hasPrefix("Failed after") == true)
    }

    @Test("done with nothing running creates a finished activity")
    func doneCreates() {
        let (store, model, _) = makeStore()
        let response = store.apply(Request(command: .done, title: "Build finished", sound: true))
        #expect(response.ok)
        #expect(model.activities.count == 1)
        #expect(model.activities[0].state == .succeeded)
        #expect(model.activities[0].title == "Build finished")
        #expect(model.alert?.title == "Build finished")

        // Without a title there is nothing to show, so it is an error.
        #expect(store.apply(Request(command: .done)).ok == false)
        // With an unknown id and a title, a finished activity with that id appears.
        #expect(store.apply(Request(command: .fail, id: "x", title: "X broke")).ok)
        #expect(model.activities.first { $0.id == "x" }?.state == .failed)
        // With an unknown id and no title, an error.
        #expect(store.apply(Request(command: .fail, id: "y")).ok == false)
    }

    @Test("a newer alert replaces an older one")
    func alertReplaced() {
        let (store, model, _) = makeStore()
        store.apply(Request(command: .done, id: "a", title: "A"))
        #expect(model.alert?.id == "a")
        store.apply(Request(command: .fail, id: "b", title: "B"))
        #expect(model.alert?.id == "b")
    }

    @Test("alert clears after the alert duration")
    func alertClears() async throws {
        let model = NotchViewModel()
        let store = ActivityStore(model: model, alertDuration: 0.05, finishedDuration: 0.1)
        store.playsSounds = false
        store.apply(Request(command: .done, id: "a", title: "A"))
        #expect(model.alert != nil)
        // Generous margin: under a full parallel test run the removal task
        // can land well after its 100 ms.
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(model.alert == nil)
        #expect(model.activities.isEmpty, "the finished activity expires after its timeout")
    }

    @Test("sorting: waiting, then running by update time, then finished by end time")
    func sorting() {
        let (store, model, clock) = makeStore()
        store.apply(Request(command: .push, id: "r1", title: "r1"))
        clock.tick()
        store.apply(Request(command: .push, id: "r2", title: "r2"))
        clock.tick()
        store.apply(Request(command: .push, id: "f1", title: "f1"))
        clock.tick()
        store.apply(Request(command: .done, id: "f1"))
        clock.tick()
        store.apply(Request(command: .push, id: "f2", title: "f2"))
        clock.tick()
        store.apply(Request(command: .fail, id: "f2"))
        clock.tick()
        store.apply(Request(command: .update, id: "r1", progress: 50))

        #expect(model.activities.map(\.id) == ["r1", "r2", "f2", "f1"])

        clock.tick()
        store.apply(Request(command: .wait, id: "r2"))
        #expect(model.activities.map(\.id) == ["r2", "r1", "f2", "f1"])
    }

    @Test("the list is capped at 20 by dropping the oldest finished")
    func cap() {
        let (store, model, clock) = makeStore()
        store.apply(Request(command: .push, id: "running", title: "still going"))
        for index in 0..<25 {
            clock.tick()
            store.apply(Request(command: .done, id: "f\(index)", title: "f\(index)"))
        }
        #expect(model.activities.count == ActivityStore.maxActivities)
        #expect(model.activities[0].id == "running")
        #expect(model.activities[1].id == "f24")
        #expect(model.activities.last?.id == "f6")
        #expect(!model.activities.contains { $0.id == "f0" })
    }

    @Test("remove and clear")
    func removeAndClear() {
        let (store, model, _) = makeStore()
        store.apply(Request(command: .push, id: "a", title: "A"))
        store.apply(Request(command: .done, id: "b", title: "B"))
        #expect(model.alert?.id == "b")

        #expect(store.apply(Request(command: .remove, id: "b")).ok)
        #expect(model.activities.map(\.id) == ["a"])
        #expect(model.alert == nil, "removing the announced activity clears the banner")
        #expect(store.apply(Request(command: .remove, id: "b")).ok == false)
        #expect(store.apply(Request(command: .remove)).ok == false)

        store.apply(Request(command: .fail, id: "c", title: "C"))
        let cleared = store.apply(Request(command: .clear))
        #expect(cleared.ok)
        #expect(cleared.activities?.isEmpty == true)
        #expect(model.activities.isEmpty)
        #expect(model.alert == nil)
        #expect(model.presentation == .closed)
    }

    @Test("list and ping")
    func listAndPing() {
        let (store, _, _) = makeStore()
        store.apply(Request(command: .push, id: "a", title: "A"))
        let list = store.apply(Request(command: .list))
        #expect(list.ok)
        #expect(list.activities?.map(\.id) == ["a"])

        let ping = store.apply(Request(command: .ping))
        #expect(ping.ok)
        #expect(ping.version == Response.currentVersion)
        #expect(ping.activities == nil)
    }

    @Test("URL handler applies parsed requests and tags the source")
    func urlHandler() {
        let (store, model, _) = makeStore()
        ActivityURLHandler.handle(
            [
                URL(string: "notch://push?id=deploy&title=Deploying%20site&progress=40")!,
                URL(string: "https://example.com/not-ours")!,
                URL(string: "notch://update?id=deploy&progress=90")!,
            ],
            store: store
        )
        #expect(model.activities.count == 1)
        #expect(model.activities[0].progress == 90)
        #expect(model.activities[0].source == "url")
    }

    @Test("view helpers pick symbols and words from the state")
    func viewHelpers() {
        let running = Activity(id: "a", title: "t", progress: 40)
        #expect(running.resolvedSymbol == "arrow.triangle.2.circlepath")
        #expect(running.percentText == "40%")
        #expect(running.stateWord == "Running")
        #expect(Activity(id: "a", title: "t", icon: "hammer").resolvedSymbol == "hammer")
        #expect(Activity(id: "a", title: "t", icon: "not.a.real.symbol.name").resolvedSymbol == "arrow.triangle.2.circlepath")
        #expect(Activity(id: "a", title: "t", state: .succeeded).stateWord == "Done")
        #expect(Activity(id: "a", title: "t", state: .failed).resolvedSymbol == "xmark.circle.fill")
        let waiting = Activity(id: "a", title: "t", state: .waiting)
        #expect(waiting.resolvedSymbol == "hand.raised.fill")
        #expect(waiting.stateWord == "Needs you")
        #expect(waiting.statusText == "Waiting for you")
        let timer = Activity(id: "a", title: "t", endsAt: Date().addingTimeInterval(1500))
        #expect(timer.resolvedSymbol == "timer")
        #expect(timer.percentText == "25:00")
        let linked = Activity(id: "a", title: "t", url: URL(string: "https://github.com/x/y/runs/1"))
        #expect(linked.linkHint == "Open github.com")
        #expect(Activity(id: "a", title: "t", url: URL(fileURLWithPath: "/tmp/build.log")).linkHint == "Open build.log")
    }

    @Test("push, update, done and fail carry a link; bad links are refused")
    func links() {
        let (store, model, _) = makeStore()
        store.apply(Request(command: .push, id: "ci", title: "Tests", url: "https://ci.example.com/run/7"))
        #expect(model.activities[0].url?.absoluteString == "https://ci.example.com/run/7")
        // A push without a link keeps the one it had, like the source.
        store.apply(Request(command: .push, id: "ci", title: "Tests again"))
        #expect(model.activities[0].url?.host == "ci.example.com")
        store.apply(Request(command: .update, id: "ci", url: "/tmp/build.log"))
        #expect(model.activities[0].url?.isFileURL == true)
        store.apply(Request(command: .done, id: "ci", url: "vscode://file/tmp/build.log"))
        #expect(model.activities[0].url?.scheme == "vscode")

        let bad = store.apply(Request(command: .push, id: "x", title: "x", url: "not a link"))
        #expect(!bad.ok)
        #expect(bad.error?.contains("url") == true)
        #expect(!store.apply(Request(command: .done, title: "x", url: "example.com")).ok)
    }

    @Test("wait marks an activity as needing the user, announces it, and update resumes it")
    func waiting() {
        let (store, model, clock) = makeStore()
        store.apply(Request(command: .push, id: "agent", title: "Claude is working", source: "agent"))
        clock.tick()
        store.apply(Request(command: .push, id: "build", title: "Building"))
        clock.tick()

        let response = store.apply(Request(command: .wait, id: "agent", title: "Claude needs you", subtitle: "Allow Bash?"))
        #expect(response.ok)
        let agent = model.activities.first { $0.id == "agent" }
        #expect(agent?.state == .waiting)
        #expect(agent?.isRunning == true)
        #expect(agent?.isFinished == false)
        #expect(agent?.title == "Claude needs you")
        #expect(agent?.subtitle == "Allow Bash?")
        #expect(model.alert?.id == "agent", "waiting is announced like a finished activity")
        #expect(model.activities.map(\.id) == ["agent", "build"], "waiting sorts above running")
        #expect(model.activeActivity?.id == "agent", "the compact pill follows the waiting one")

        clock.tick()
        store.apply(Request(command: .update, id: "agent", subtitle: "Running tests"))
        #expect(model.activities.first { $0.id == "agent" }?.state == .running)

        // Without an id, wait picks the most recent running activity.
        clock.tick()
        store.apply(Request(command: .wait))
        #expect(model.activities[0].id == "agent")
        #expect(model.activities[0].state == .waiting)

        // A wait with nothing running and no title is an error; with a title it creates one.
        store.apply(Request(command: .clear))
        #expect(!store.apply(Request(command: .wait)).ok)
        #expect(store.apply(Request(command: .wait, title: "Password please")).ok)
        #expect(model.activities[0].state == .waiting)
    }

    @Test("a push with a duration is a timer that ticks to done on its own")
    func timer() {
        let (store, model, clock) = makeStore()
        let response = store.apply(Request(command: .push, id: "focus", title: "Focus", sound: true, duration: 100))
        #expect(response.ok)
        let timer = model.activities[0]
        #expect(timer.isTimer)
        #expect(timer.progress == 0)
        #expect(timer.icon == "timer")
        #expect(timer.remaining(at: clock.now) == 100)

        clock.tick(25)
        store.tickTimers()
        #expect(model.activities[0].progress == 25)
        #expect(model.activities[0].state == .running)
        #expect(model.activities[0].remaining(at: clock.now) == 75)
        #expect(DurationText.clock(75) == "1:15")

        clock.tick(80)
        store.tickTimers()
        let done = model.activities[0]
        #expect(done.state == .succeeded)
        #expect(done.progress == 100)
        #expect(done.subtitle == "Time is up")
        #expect(done.endsAt == nil)
        #expect(model.alert?.id == "focus")

        // Pushing a timer again restarts it from now.
        clock.tick(10)
        store.apply(Request(command: .push, id: "focus", title: "Focus", duration: 60))
        #expect(model.activities[0].startedAt == clock.now)
        #expect(model.activities[0].remaining(at: clock.now) == 60)

        #expect(!store.apply(Request(command: .push, id: "t", title: "t", duration: 0)).ok)
        #expect(!store.apply(Request(command: .push, id: "t", title: "t", duration: 30 * 3600)).ok)
    }
}
