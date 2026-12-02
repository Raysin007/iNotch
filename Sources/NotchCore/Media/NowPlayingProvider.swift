import Foundation

/// A source of "what is playing right now" for one media app.
///
/// Swift note: a `protocol` is like a TypeScript interface. Anything that
/// adopts it promises to provide these members, and the service only talks to
/// the protocol, so a new provider can be dropped in without touching the rest.
///
/// Today the only implementation is `ScriptingNowPlayingProvider`, which asks
/// Music or Spotify over AppleScript. A future option is a provider built on
/// ungive/mediaremote-adapter (BSD-3-Clause, so the license is fine), which
/// reads the system wide now playing state for every app. It needs a helper
/// framework and a perl script bundled next to the app, so it is not done yet.
/// See research notes 1 and 2.
@MainActor
protocol NowPlayingProvider: AnyObject {
    /// Shown as a small label in the card, for example "Music".
    var name: String { get }
    /// The app this provider watches, for example "com.apple.Music".
    var bundleIdentifier: String { get }
    var app: NowPlayingInfo.App { get }
    /// True when the watched app has a process right now. Providers must never
    /// talk to an app that is not running, because an Apple event would launch it.
    var isAppRunning: Bool { get }

    /// The current track, or nil when the app is stopped or not running.
    /// Throws `NowPlayingError` when the app refused or the script failed.
    func snapshot() async throws -> NowPlayingInfo?

    func playPause()
    func next()
    func previous()
    /// Jumps to a position in the current track, in seconds from its start.
    func seek(to seconds: TimeInterval)
}

/// Why a provider could not answer.
enum NowPlayingError: Error, Equatable {
    /// The user has not allowed us to control the app (Apple event error -1743
    /// or -1744). The service stops asking that app for a while.
    case notPermitted
    /// The app quit between our running check and the script (-600).
    case notRunning
    /// Anything else, with the AppleScript error number and message.
    case script(code: Int, message: String)

    /// Maps the error number NSAppleScript reports to one of our cases.
    init(appleScriptErrorNumber code: Int, message: String) {
        switch code {
        case -1743, -1744: self = .notPermitted
        case -600: self = .notRunning
        default: self = .script(code: code, message: message)
        }
    }

    /// The one line hint shown in the card when permission is missing.
    static let permissionHint =
        "Allow iNotch to control Music and Spotify in System Settings > Privacy & Security > Automation"
}

/// One item of an AppleScript result, reduced to the three shapes we care about
/// so the parser can be tested without touching Apple events.
enum ScriptValue: Equatable {
    case string(String)
    case number(Double)
    case missing

    var string: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var number: Double? {
        if case .number(let value) = self { return value }
        return nil
    }
}

/// The parsed state script result: the track plus what is needed to fetch its artwork.
struct ParsedNowPlaying: Equatable {
    var info: NowPlayingInfo
    /// Spotify hands out a URL for the cover. Music returns the bytes instead.
    var artworkURL: URL?
    /// Changes when the track changes, so artwork is only refetched then.
    var trackKey: String
}

/// Turns the list the state script returns into a `NowPlayingInfo`.
///
/// Both scripts return the same list shape so one parser serves both apps:
///
///     {state, title, artist, album, position seconds, duration, artwork url}
///
/// `state` is "playing", "paused" or "stopped". A stopped app returns just
/// `{"stopped"}`. Spotify reports the duration in milliseconds, Music in seconds.
enum NowPlayingScriptParser {
    static func parse(
        _ values: [ScriptValue],
        app: NowPlayingInfo.App,
        durationInMilliseconds: Bool
    ) -> ParsedNowPlaying? {
        guard let state = values.first?.string, state != "stopped" else { return nil }
        guard values.count >= 6 else { return nil }
        guard let title = values[1].string?.trimmingCharacters(in: .whitespaces), !title.isEmpty else {
            return nil
        }

        let artist = values[2].string ?? ""
        let album = values[3].string.flatMap { $0.isEmpty ? nil : $0 }

        var duration = values[5].number
        if durationInMilliseconds, let value = duration { duration = value / 1000 }
        if let value = duration, value <= 0 { duration = nil }

        var elapsed = values[4].number
        if let value = elapsed, value < 0 { elapsed = nil }

        let artworkURL = values.count > 6
            ? values[6].string.flatMap { $0.isEmpty ? nil : URL(string: $0) }
            : nil

        let info = NowPlayingInfo(
            app: app,
            title: title,
            artist: artist,
            album: album,
            isPlaying: state == "playing",
            artworkData: nil,
            duration: duration,
            elapsed: elapsed
        )
        return ParsedNowPlaying(
            info: info,
            artworkURL: artworkURL,
            trackKey: "\(title)\u{1F}\(artist)\u{1F}\(album ?? "")"
        )
    }
}
