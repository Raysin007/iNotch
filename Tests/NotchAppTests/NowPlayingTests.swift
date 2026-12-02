import Foundation
import Testing
@testable import NotchCore

@Suite("Now playing script parser")
struct NowPlayingScriptParserTests {
    @Test("parses a Spotify result and converts milliseconds to seconds")
    func spotify() {
        let values: [ScriptValue] = [
            .string("playing"),
            .string("Song"),
            .string("Artist"),
            .string("Album"),
            .number(42.5),
            .number(215_000),
            .string("https://i.scdn.co/image/abc"),
        ]
        let parsed = NowPlayingScriptParser.parse(values, app: .spotify, durationInMilliseconds: true)
        let info = try? #require(parsed?.info)
        #expect(info?.app == .spotify)
        #expect(info?.title == "Song")
        #expect(info?.artist == "Artist")
        #expect(info?.album == "Album")
        #expect(info?.isPlaying == true)
        #expect(info?.elapsed == 42.5)
        #expect(info?.duration == 215)
        #expect(info?.artworkData == nil)
        #expect(parsed?.artworkURL == URL(string: "https://i.scdn.co/image/abc"))
    }

    @Test("parses a paused Music result with seconds and no artwork url")
    func music() {
        let values: [ScriptValue] = [
            .string("paused"),
            .string("Track"),
            .string("Band"),
            .string(""),
            .number(10),
            .number(180),
            .string(""),
        ]
        let parsed = NowPlayingScriptParser.parse(values, app: .music, durationInMilliseconds: false)
        #expect(parsed?.info.isPlaying == false)
        #expect(parsed?.info.album == nil)
        #expect(parsed?.info.duration == 180)
        #expect(parsed?.artworkURL == nil)
    }

    @Test("a stopped app gives nothing")
    func stopped() {
        #expect(NowPlayingScriptParser.parse([.string("stopped")], app: .music, durationInMilliseconds: false) == nil)
        #expect(NowPlayingScriptParser.parse([], app: .music, durationInMilliseconds: false) == nil)
    }

    @Test("a short or titleless list gives nothing")
    func malformed() {
        let short: [ScriptValue] = [.string("playing"), .string("Song"), .string("Artist")]
        #expect(NowPlayingScriptParser.parse(short, app: .spotify, durationInMilliseconds: true) == nil)

        let noTitle: [ScriptValue] = [.string("playing"), .missing, .string("Artist"), .missing, .number(1), .number(2)]
        #expect(NowPlayingScriptParser.parse(noTitle, app: .spotify, durationInMilliseconds: true) == nil)
    }

    @Test("missing numbers and zero durations become nil")
    func missingNumbers() {
        let values: [ScriptValue] = [
            .string("playing"), .string("Song"), .missing, .missing, .missing, .number(0),
        ]
        let parsed = NowPlayingScriptParser.parse(values, app: .music, durationInMilliseconds: false)
        #expect(parsed?.info.artist == "")
        #expect(parsed?.info.elapsed == nil)
        #expect(parsed?.info.duration == nil)
    }

    @Test("the track key changes with the track, not with the position")
    func trackKey() {
        let a = NowPlayingScriptParser.parse(
            [.string("playing"), .string("Song"), .string("Artist"), .string("Album"), .number(1), .number(100)],
            app: .music, durationInMilliseconds: false
        )
        let b = NowPlayingScriptParser.parse(
            [.string("playing"), .string("Song"), .string("Artist"), .string("Album"), .number(50), .number(100)],
            app: .music, durationInMilliseconds: false
        )
        let c = NowPlayingScriptParser.parse(
            [.string("playing"), .string("Other"), .string("Artist"), .string("Album"), .number(1), .number(100)],
            app: .music, durationInMilliseconds: false
        )
        #expect(a?.trackKey == b?.trackKey)
        #expect(a?.trackKey != c?.trackKey)
    }
}

@Suite("Now playing errors")
struct NowPlayingErrorTests {
    @Test("Apple event error numbers map to our cases")
    func mapping() {
        #expect(NowPlayingError(appleScriptErrorNumber: -1743, message: "") == .notPermitted)
        #expect(NowPlayingError(appleScriptErrorNumber: -1744, message: "") == .notPermitted)
        #expect(NowPlayingError(appleScriptErrorNumber: -600, message: "") == .notRunning)
        #expect(NowPlayingError(appleScriptErrorNumber: -1728, message: "no such object")
            == .script(code: -1728, message: "no such object"))
    }
}

/// Records every script it is asked to run instead of sending Apple events.
@MainActor
final class FakeExecutor: AppleEventExecutor {
    var sources: [String] = []
    var result: [ScriptValue] = [.string("stopped")]
    var error: NowPlayingError?

    func run(_ source: String) throws -> [ScriptValue] {
        sources.append(source)
        if let error { throw error }
        return result
    }

    func runForData(_ source: String) throws -> Data? {
        sources.append(source)
        if let error { throw error }
        return nil
    }
}

@Suite("Scripting provider guard")
@MainActor
struct ScriptingProviderGuardTests {
    @Test("never sends an Apple event while the app is not running")
    func notRunning() async throws {
        let executor = FakeExecutor()
        let provider = ScriptingNowPlayingProvider(
            spec: .music,
            isRunning: { _ in false },
            executor: executor
        )

        let info = try await provider.snapshot()
        #expect(info == nil)
        provider.playPause()
        provider.next()
        provider.previous()
        #expect(executor.sources.isEmpty)
    }

    @Test("talks to the app once it is running")
    func running() async throws {
        let executor = FakeExecutor()
        executor.result = [
            .string("playing"), .string("Song"), .string("Artist"), .string("Album"), .number(5), .number(200), .string(""),
        ]
        var checked: [String] = []
        let provider = ScriptingNowPlayingProvider(
            spec: .music,
            isRunning: { id in
                checked.append(id)
                return true
            },
            executor: executor
        )

        let info = try await provider.snapshot()
        #expect(info?.title == "Song")
        #expect(checked == ["com.apple.Music"])
        // The state script, then the artwork script for the new track.
        #expect(executor.sources.count == 2)
        #expect(executor.sources[0].contains("tell application \"Music\""))
        #expect(executor.sources[1].contains("raw data of artwork 1"))

        // Same track again: no second artwork read.
        _ = try await provider.snapshot()
        #expect(executor.sources.count == 3)

        provider.playPause()
        #expect(executor.sources.last?.contains("playpause") == true)
    }

    @Test("permission errors are passed through untouched")
    func notPermitted() async {
        let executor = FakeExecutor()
        executor.error = .notPermitted
        let provider = ScriptingNowPlayingProvider(spec: .spotify, isRunning: { _ in true }, executor: executor)

        await #expect(throws: NowPlayingError.notPermitted) {
            try await provider.snapshot()
        }
    }
}

/// A provider with scripted answers, for the service tests.
@MainActor
final class FakeProvider: NowPlayingProvider {
    let name: String
    let bundleIdentifier: String
    let app: NowPlayingInfo.App
    var isAppRunning = true
    var answer: Result<NowPlayingInfo?, NowPlayingError> = .success(nil)
    var snapshots = 0
    var commands: [String] = []

    init(name: String, bundleIdentifier: String, app: NowPlayingInfo.App) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.app = app
    }

    func snapshot() async throws -> NowPlayingInfo? {
        snapshots += 1
        return try answer.get()
    }

    func playPause() { commands.append("playPause") }
    func next() { commands.append("next") }
    func previous() { commands.append("previous") }
    func seek(to seconds: TimeInterval) { commands.append("seek \(Int(seconds))") }
}

@Suite("Now playing service")
@MainActor
struct NowPlayingServiceTests {
    @Test("a playing app wins over a paused one and sets the status")
    func playingWins() async {
        let model = NotchViewModel()
        let music = FakeProvider(name: "Music", bundleIdentifier: "com.apple.Music", app: .music)
        let spotify = FakeProvider(name: "Spotify", bundleIdentifier: "com.spotify.client", app: .spotify)
        music.answer = .success(NowPlayingInfo(app: .music, title: "Paused", artist: "a", isPlaying: false))
        spotify.answer = .success(NowPlayingInfo(app: .spotify, title: "Playing", artist: "b", isPlaying: true))

        let service = NowPlayingService(model: model, providers: [music, spotify])
        let anyRunning = await service.poll()

        #expect(anyRunning == true)
        #expect(model.nowPlaying?.title == "Playing")
        #expect(model.mediaStatus == .active)

        service.next()
        #expect(spotify.commands == ["next"])
        #expect(music.commands.isEmpty)
    }

    @Test("apps that are not running are skipped and the status stays idle")
    func skipsNotRunning() async {
        let model = NotchViewModel()
        let music = FakeProvider(name: "Music", bundleIdentifier: "com.apple.Music", app: .music)
        music.isAppRunning = false

        let service = NowPlayingService(model: model, providers: [music])
        let anyRunning = await service.poll()

        #expect(anyRunning == false)
        #expect(music.snapshots == 0)
        #expect(model.nowPlaying == nil)
        #expect(model.mediaStatus == .idle)
    }

    @Test("a permission error marks media unavailable and pauses that app")
    func permission() async {
        let model = NotchViewModel()
        let music = FakeProvider(name: "Music", bundleIdentifier: "com.apple.Music", app: .music)
        music.answer = .failure(.notPermitted)

        var clock = Date(timeIntervalSince1970: 1_000_000)
        let service = NowPlayingService(model: model, providers: [music], now: { clock })

        await service.poll()
        #expect(model.mediaStatus == .unavailable(NowPlayingError.permissionHint))
        #expect(music.snapshots == 1)

        // Four minutes later: still paused, no new Apple event.
        clock = clock.addingTimeInterval(4 * 60)
        await service.poll()
        #expect(music.snapshots == 1)

        // After five minutes it asks again.
        clock = clock.addingTimeInterval(2 * 60)
        music.answer = .success(NowPlayingInfo(app: .music, title: "Back", artist: "a", isPlaying: true))
        await service.poll()
        #expect(music.snapshots == 2)
        #expect(model.mediaStatus == .active)
        #expect(model.nowPlaying?.title == "Back")
    }

    @Test("a paused track stays for a minute and then goes away")
    func pausedTimeout() async {
        let model = NotchViewModel()
        let music = FakeProvider(name: "Music", bundleIdentifier: "com.apple.Music", app: .music)
        music.answer = .success(NowPlayingInfo(app: .music, title: "Paused", artist: "a", isPlaying: false))

        var clock = Date(timeIntervalSince1970: 1_000_000)
        let service = NowPlayingService(model: model, providers: [music], now: { clock })

        await service.poll()
        #expect(model.nowPlaying?.title == "Paused")
        #expect(model.presentation == .closed, "paused media never shows a pill")

        clock = clock.addingTimeInterval(30)
        await service.poll()
        #expect(model.nowPlaying?.title == "Paused")

        clock = clock.addingTimeInterval(31)
        await service.poll()
        #expect(model.nowPlaying == nil)
        #expect(model.mediaStatus == .idle)
    }
}
