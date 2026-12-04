import Foundation
import Testing
import NotchProtocol
@testable import NotchCore

@Suite("Download tracker")
struct DownloadTrackerTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func file(_ name: String, _ size: UInt64, at date: Date, directory: Bool = false, total: UInt64? = nil) -> DownloadEntry {
        DownloadEntry(name: name, isDirectory: directory, size: size, modified: date, reportedBytes: total == nil ? nil : size, reportedTotal: total)
    }

    func ids() -> () -> String {
        var next = 0
        return { next += 1; return "d\(next)" }
    }

    @Test("Chrome: Unconfirmed is renamed, grows, then finishes under its real name")
    func chrome() {
        var tracker = DownloadTracker(makeID: ids())
        var events = tracker.update(entries: [file("Unconfirmed 123.crdownload", 0, at: t0)], now: t0)
        #expect(events.first == .started(id: "d1", name: "Unconfirmed 123"))

        events = tracker.update(entries: [file("app.dmg.crdownload", 1_000_000, at: t0 + 1)], now: t0 + 1)
        #expect(events == [.progress(id: "d1", name: "app.dmg", bytes: 1_000_000, total: nil, bytesPerSecond: nil)])

        events = tracker.update(entries: [file("app.dmg.crdownload", 3_000_000, at: t0 + 3)], now: t0 + 3)
        #expect(events == [.progress(id: "d1", name: "app.dmg", bytes: 3_000_000, total: nil, bytesPerSecond: 1_000_000)])

        events = tracker.update(entries: [file("app.dmg", 4_000_000, at: t0 + 4)], now: t0 + 4)
        #expect(events == [.finished(id: "d1", name: "app.dmg", size: 4_000_000)])
        #expect(!tracker.isTracking)
    }

    @Test("Firefox: the empty placeholder next to .part does not count as finished")
    func firefox() {
        var tracker = DownloadTracker(makeID: ids())
        _ = tracker.update(entries: [file("song.mp3", 0, at: t0), file("song.mp3.part", 10, at: t0)], now: t0)
        let growing = tracker.update(entries: [file("song.mp3", 0, at: t0), file("song.mp3.part", 500, at: t0 + 1)], now: t0 + 1)
        #expect(growing.count == 1)
        let done = tracker.update(entries: [file("song.mp3", 900, at: t0 + 2)], now: t0 + 2)
        #expect(done == [.finished(id: "d1", name: "song.mp3", size: 900)])
    }

    @Test("Safari: the bundle's total gives a real percentage; a plain file named .download is ignored")
    func safari() {
        var tracker = DownloadTracker(makeID: ids())
        let events = tracker.update(entries: [
            file("movie.mov.download", 250, at: t0, directory: true, total: 1_000),
            file("notes.download", 5, at: t0),
        ], now: t0)
        #expect(events == [
            .started(id: "d1", name: "movie.mov"),
            .progress(id: "d1", name: "movie.mov", bytes: 250, total: 1_000, bytesPerSecond: nil),
        ])
    }

    @Test("cancelled downloads go away; old leftovers are ignored until they change")
    func cancelledAndLeftovers() {
        var tracker = DownloadTracker(makeID: ids())
        let old = file("crashed.zip.crdownload", 100, at: t0 - 3_600)
        #expect(tracker.update(entries: [old, file("big.iso.crdownload", 10, at: t0)], now: t0).count == 2)

        // The user cancelled big.iso: marker gone and no final file.
        #expect(tracker.update(entries: [old], now: t0 + 1) == [.gone(id: "d1")])

        // The leftover stays ignored, until the browser resumes it.
        #expect(tracker.update(entries: [old], now: t0 + 2).isEmpty)
        let resumed = tracker.update(entries: [file("crashed.zip.crdownload", 200, at: t0 + 3)], now: t0 + 3)
        #expect(resumed.first == .started(id: "d2", name: "crashed.zip"))
    }

    @Test("a download that stops growing for two minutes is dropped")
    func stalled() {
        var tracker = DownloadTracker(makeID: ids())
        let entry = file("slow.bin.crdownload", 10, at: t0)
        _ = tracker.update(entries: [entry], now: t0)
        #expect(tracker.update(entries: [entry], now: t0 + 60).isEmpty)
        #expect(tracker.update(entries: [entry], now: t0 + 121) == [.gone(id: "d1")])
        #expect(tracker.update(entries: [entry], now: t0 + 200).isEmpty)
    }

    @Test("the subtitle shows size, total and speed")
    @MainActor
    func subtitle() {
        #expect(DownloadsWatcher.subtitle(bytes: 12_000_000, total: nil, speed: nil) == "12 MB")
        #expect(DownloadsWatcher.subtitle(bytes: 12_000_000, total: 80_000_000, speed: 2_100_000) == "12 MB of 80 MB, 2.1 MB/s")
    }
}

@Suite("Downloads watcher")
@MainActor
struct DownloadsWatcherTests {
    @Test("a file in a real folder goes from running with progress to done with a Finder link")
    func realFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notch-downloads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let model = NotchViewModel()
        let store = ActivityStore(model: model)
        var clock = Date()
        let watcher = DownloadsWatcher(model: model, store: store, folder: folder, now: { clock })

        let partial = folder.appendingPathComponent("report.pdf.crdownload")
        try Data(count: 2_000).write(to: partial)
        watcher.scanNow()
        #expect(model.downloadsStatus == .active)
        let running = try #require(model.activities.first)
        #expect(running.title == "report.pdf")
        #expect(running.state == .running)
        #expect(running.source == DownloadsWatcher.source)
        #expect(running.subtitle == "2 KB")

        clock += 1
        try FileManager.default.moveItem(at: partial, to: folder.appendingPathComponent("report.pdf"))
        watcher.scanNow()
        let done = try #require(model.activities.first)
        #expect(done.state == .succeeded)
        #expect(done.subtitle == "Downloaded, 2 KB")
        #expect(done.url?.lastPathComponent == "report.pdf")
        #expect(done.linkHint == "Show report.pdf in Finder")
        watcher.stop()
    }

    @Test("scan reads off the main thread and still lands the activity")
    func backgroundScan() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notch-downloads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(count: 10).write(to: folder.appendingPathComponent("a.zip.crdownload"))

        let model = NotchViewModel()
        let watcher = DownloadsWatcher(model: model, store: ActivityStore(model: model), folder: folder)
        watcher.scan()
        watcher.scan() // a second request while the first runs is folded in
        for _ in 0..<40 where model.activities.isEmpty {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        #expect(model.activities.map(\.title) == ["a.zip"])
        watcher.stop()
    }

    @Test("a folder that cannot be read shows the permission hint")
    func unreadable() {
        let model = NotchViewModel()
        let watcher = DownloadsWatcher(model: model, store: ActivityStore(model: model), folder: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"))
        watcher.scanNow()
        #expect(model.downloadsStatus == .unavailable(DownloadsWatcher.deniedHint))
    }
}
