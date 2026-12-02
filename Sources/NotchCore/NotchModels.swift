import AppKit
import Foundation
import NotchProtocol

/// Transient volume or brightness indicator.
struct HUDState: Equatable {
    enum Kind: Equatable {
        case volume
        case brightness
    }

    var kind: Kind
    /// 0...1
    var level: Double
    var isMuted = false

    var symbolName: String {
        switch kind {
        case .volume:
            if isMuted || level <= 0.001 { return "speaker.slash.fill" }
            if level < 0.34 { return "speaker.wave.1.fill" }
            if level < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .brightness:
            return level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        }
    }
}

/// What is playing in a media app right now.
struct NowPlayingInfo: Equatable {
    enum App: String, Equatable {
        case music
        case spotify
        case other
    }

    var app: App
    var title: String
    var artist: String
    var album: String?
    var isPlaying: Bool
    /// PNG or JPEG bytes, decoded by the view. Kept as data so the struct is Equatable.
    var artworkData: Data?
    var duration: TimeInterval?
    var elapsed: TimeInterval?

    var artwork: NSImage? { artworkData.flatMap(NSImage.init(data:)) }
}

/// Why now playing or the calendar is unavailable, shown as a one line hint.
enum FeatureStatus: Equatable {
    case idle
    case active
    /// Shown as a hint. Keep it to one short sentence.
    case unavailable(String)
}

/// A file dropped onto the notch.
struct ShelfItem: Identifiable, Equatable, Hashable, Codable {
    var id: UUID
    var url: URL
    var addedAt: Date

    init(id: UUID = UUID(), url: URL, addedAt: Date = Date()) {
        self.id = id
        self.url = url
        self.addedAt = addedAt
    }

    var name: String { url.lastPathComponent }
}

/// The next calendar event worth showing.
struct CalendarEvent: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?
    /// A video call link found in the event's URL, location or notes.
    var joinURL: URL?
    /// The calendar's colour as sRGB components, so the struct stays Equatable.
    var calendarColor: ColorComponents?

    struct ColorComponents: Equatable {
        var red: Double
        var green: Double
        var blue: Double
    }

    var hasStarted: Bool { Date() >= start }
}
