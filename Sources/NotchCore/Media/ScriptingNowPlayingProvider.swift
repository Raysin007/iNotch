import AppKit
import Foundation

/// Reads Music or Spotify over AppleScript, in process, with NSAppleScript
/// (research notes 3 and 4).
///
/// The one rule that matters: never send an Apple event to an app that is not
/// running, because `tell application "Music"` launches it. Every entry point
/// checks `isAppRunning` first. The check is injectable so a test can prove it.
@MainActor
final class ScriptingNowPlayingProvider: NowPlayingProvider {
    /// Everything that differs between the two apps.
    struct AppSpec {
        var name: String
        var bundleIdentifier: String
        var app: NowPlayingInfo.App
        var durationInMilliseconds: Bool
        var stateScript: String
        /// Music only: a second script that returns the cover bytes.
        var artworkScript: String?

        static let music = AppSpec(
            name: "Music",
            bundleIdentifier: "com.apple.Music",
            app: .music,
            durationInMilliseconds: false,
            stateScript: Scripts.state(app: "Music", artworkURL: false),
            artworkScript: Scripts.musicArtwork
        )

        static let spotify = AppSpec(
            name: "Spotify",
            bundleIdentifier: "com.spotify.client",
            app: .spotify,
            durationInMilliseconds: true,
            stateScript: Scripts.state(app: "Spotify", artworkURL: true),
            artworkScript: nil
        )
    }

    let spec: AppSpec
    private let isRunning: @MainActor (String) -> Bool
    private let executor: AppleEventExecutor
    private let artworkCache: ArtworkCache

    /// Music artwork bytes for the current track, keyed by track so it is read
    /// once per track. A nil value means "asked, there is none".
    private var musicArtwork: (key: String, data: Data?)?

    /// Swift note: default argument values are evaluated outside the main
    /// actor, so main actor types cannot be defaults. Passing nil and filling
    /// in the default inside the body is the usual workaround.
    init(
        spec: AppSpec,
        isRunning: (@MainActor (String) -> Bool)? = nil,
        executor: AppleEventExecutor? = nil,
        artworkCache: ArtworkCache? = nil
    ) {
        self.spec = spec
        self.isRunning = isRunning ?? RunningApps.isRunning
        self.executor = executor ?? NSAppleScriptExecutor()
        self.artworkCache = artworkCache ?? ArtworkCache()
    }

    var name: String { spec.name }
    var bundleIdentifier: String { spec.bundleIdentifier }
    var app: NowPlayingInfo.App { spec.app }
    var isAppRunning: Bool { isRunning(spec.bundleIdentifier) }

    func snapshot() async throws -> NowPlayingInfo? {
        guard isAppRunning else { return nil }
        let values = try executor.run(spec.stateScript)
        guard var parsed = NowPlayingScriptParser.parse(
            values,
            app: spec.app,
            durationInMilliseconds: spec.durationInMilliseconds
        ) else { return nil }

        parsed.info.artworkData = artwork(for: parsed)
        return parsed.info
    }

    func playPause() { send(Scripts.command(app: spec.name, verb: "playpause")) }
    func next() { send(Scripts.command(app: spec.name, verb: "next track")) }
    func previous() { send(Scripts.command(app: spec.name, verb: "previous track")) }
    func seek(to seconds: TimeInterval) { send(Scripts.seek(app: spec.name, seconds: seconds)) }

    private func send(_ source: String) {
        guard isAppRunning else { return }
        do {
            _ = try executor.run(source)
        } catch {
            NotchLog.error("media", "\(spec.name) command failed: \(error)")
        }
    }

    // MARK: Artwork

    private func artwork(for parsed: ParsedNowPlaying) -> Data? {
        if let url = parsed.artworkURL {
            return artworkCache.artwork(for: url)
        }
        guard let script = spec.artworkScript else { return nil }
        if let cached = musicArtwork, cached.key == parsed.trackKey {
            return cached.data
        }
        // A new track: ask once, remember the answer even when it is "none".
        var data: Data?
        do {
            data = try executor.runForData(script).flatMap { ArtworkScaler.thumbnail(from: $0) }
        } catch {
            NotchLog.debug("media", "\(spec.name) has no artwork for this track: \(error)")
        }
        musicArtwork = (parsed.trackKey, data)
        return data
    }

    // MARK: Script text

    enum Scripts {
        /// Returns `{state, title, artist, album, position, duration, artwork url}`
        /// or `{"stopped"}`. The state is checked before `current track` is
        /// touched, because asking a stopped app for its track is an error.
        static func state(app: String, artworkURL: Bool) -> String {
            let artwork = artworkURL ? "artwork url of t" : "\"\""
            return """
            tell application "\(app)"
                if player state is playing then
                    set s to "playing"
                else if player state is paused then
                    set s to "paused"
                else
                    return {"stopped"}
                end if
                set t to current track
                return {s, name of t, artist of t, album of t, player position, duration of t, \(artwork)}
            end tell
            """
        }

        static let musicArtwork = """
        tell application "Music"
            return raw data of artwork 1 of current track
        end tell
        """

        /// Both Music and Spotify expose a writable `player position` in seconds.
        static func seek(app: String, seconds: TimeInterval) -> String {
            command(app: app, verb: "set player position to \(String(format: "%.1f", max(0, seconds)))")
        }

        static func command(app: String, verb: String) -> String {
            """
            tell application "\(app)"
                \(verb)
            end tell
            """
        }
    }
}

/// The default running check, kept separate so tests can replace it.
enum RunningApps {
    @MainActor
    static func isRunning(_ bundleIdentifier: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleIdentifier }
    }
}
