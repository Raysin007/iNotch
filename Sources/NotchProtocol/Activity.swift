import Foundation

/// One thing happening on the Mac that the notch shows: a deploy, a build, a
/// download, an AI agent session. Posted by the `notch` CLI, the URL scheme or
/// a built-in source, and shown as a pill while it runs.
public struct Activity: Codable, Identifiable, Equatable, Hashable, Sendable {
    /// Stable identifier chosen by the client so later updates find the same
    /// activity. The CLI generates one when the caller gives none.
    public var id: String
    public var title: String
    public var subtitle: String?
    /// Percent complete, 0 to 100. Nil means indeterminate (a spinner).
    public var progress: Double?
    public var state: ActivityState
    /// SF Symbol name. Nil picks a default from the state.
    public var icon: String?
    /// Who posted it: "cli", "url", "git", "agent" and so on. Free text.
    public var source: String
    public var startedAt: Date
    public var updatedAt: Date
    public var endedAt: Date?

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        progress: Double? = nil,
        state: ActivityState = .running,
        icon: String? = nil,
        source: String = "cli",
        startedAt: Date = Date(),
        updatedAt: Date = Date(),
        endedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.progress = progress.map(Activity.clampProgress)
        self.state = state
        self.icon = icon
        self.source = source
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.endedAt = endedAt
    }

    public var isRunning: Bool { state == .running }
    public var isFinished: Bool { state != .running }

    /// Progress as a fraction 0...1 for views, or nil when indeterminate.
    public var fraction: Double? { progress.map { $0 / 100 } }

    public static func clampProgress(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }
}

public enum ActivityState: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case running
    case succeeded
    case failed
}
