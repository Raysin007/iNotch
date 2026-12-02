import Foundation

/// The wire protocol between clients (the `notch` CLI, scripts) and the app.
///
/// Transport: a Unix domain socket at `SocketPath.default`. Each request is one
/// JSON object on one line, terminated by a newline. The app answers with one
/// JSON `Response` line per request. A client may send several requests on one
/// connection or open a new connection each time.
///
/// Example request lines:
///
///     {"command":"push","id":"deploy","title":"Deploying site","progress":40}
///     {"command":"update","id":"deploy","progress":70}
///     {"command":"done","id":"deploy","title":"Site is live","sound":true}
///     {"command":"fail","id":"deploy","subtitle":"exit code 1"}
///     {"command":"wait","id":"agent","title":"Claude needs you"}
///     {"command":"push","id":"focus","title":"Focus","duration":1500}
///     {"command":"list"}
///
/// The same fields are accepted as query parameters by the URL scheme, for
/// example `notch://push?id=deploy&title=Deploying%20site&progress=40`.
public struct Request: Codable, Equatable, Sendable {
    public enum Command: String, Codable, Equatable, Sendable, CaseIterable {
        /// Create an activity, or replace one with the same id.
        case push
        /// Change fields of a running activity. Only the fields given change.
        case update
        /// Mark an activity finished successfully.
        case done
        /// Mark an activity failed.
        case fail
        /// Mark an activity as waiting for the user. It stays live and is
        /// announced like a finished one. A later `push` or `update` with the
        /// same id puts it back to running.
        case wait
        /// Remove an activity immediately, whatever its state.
        case remove
        /// Remove every activity.
        case clear
        /// Return every activity the app currently holds.
        case list
        /// Health check. The app answers `ok` with its protocol version.
        case ping
    }

    public var command: Command
    public var id: String?
    public var title: String?
    public var subtitle: String?
    /// Percent, 0 to 100.
    public var progress: Double?
    /// SF Symbol name.
    public var icon: String?
    public var source: String?
    /// Play a sound when the activity finishes (`done` and `fail` only).
    public var sound: Bool?
    /// Seconds to keep a finished activity on screen before it disappears.
    /// Nil uses the app default.
    public var timeout: Double?
    /// Opened when the user clicks the activity. http, https, file or any
    /// app's own scheme. A plain path is taken as a file.
    public var url: String?
    /// Seconds the activity runs on its own before the app marks it done
    /// (`push` only). Makes a timer: the app fills in the progress.
    public var duration: Double?

    public init(
        command: Command,
        id: String? = nil,
        title: String? = nil,
        subtitle: String? = nil,
        progress: Double? = nil,
        icon: String? = nil,
        source: String? = nil,
        sound: Bool? = nil,
        timeout: Double? = nil,
        url: String? = nil,
        duration: Double? = nil
    ) {
        self.command = command
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.progress = progress
        self.icon = icon
        self.source = source
        self.sound = sound
        self.timeout = timeout
        self.url = url
        self.duration = duration
    }
}

public struct Response: Codable, Equatable, Sendable {
    /// Bumped when the wire format changes in a way old clients cannot read.
    public static let currentVersion = 1

    public var ok: Bool
    public var version: Int
    /// The id of the activity the request touched, when there is one.
    public var id: String?
    /// Filled for `list`, and for commands that changed something, so a
    /// client can print the current state without a second round trip.
    public var activities: [Activity]?
    public var error: String?

    public init(
        ok: Bool,
        version: Int = Response.currentVersion,
        id: String? = nil,
        activities: [Activity]? = nil,
        error: String? = nil
    ) {
        self.ok = ok
        self.version = version
        self.id = id
        self.activities = activities
        self.error = error
    }

    public static func success(id: String? = nil, activities: [Activity]? = nil) -> Response {
        Response(ok: true, id: id, activities: activities)
    }

    public static func failure(_ message: String, id: String? = nil) -> Response {
        Response(ok: false, id: id, error: message)
    }
}

/// JSON coding shared by both ends so dates and keys always match.
public enum WireCoding {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// One JSON object followed by a newline, ready to write to the socket.
    public static func encodeLine<T: Encodable>(_ value: T) throws -> Data {
        var data = try encoder().encode(value)
        data.append(0x0A)
        return data
    }

    public static func decode<T: Decodable>(_ type: T.Type, from line: Data) throws -> T {
        try decoder().decode(type, from: line)
    }
}
