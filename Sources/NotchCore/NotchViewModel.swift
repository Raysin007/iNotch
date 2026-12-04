import Combine
import NotchProtocol
import SwiftUI

/// State shared between the controller (AppKit side), the feature services and
/// the SwiftUI views. Services write into it, views read from it, and the
/// `presentation` property decides what the notch looks like right now.
@MainActor
final class NotchViewModel: ObservableObject {
    // MARK: Inputs written by the controller

    /// True while the pointer is over the notch or the open content.
    @Published var isHovering = false
    /// True while a file drag hovers the notch. Opens it so the shelf can take the drop.
    @Published var isDragHovering = false
    /// Size of the physical notch (or fallback pill). Set by the controller.
    @Published var notchSize = CGSize(width: 190, height: 32)

    // MARK: Inputs written by the feature services

    /// Live activities, newest update first. Owned by `ActivityStore`.
    @Published var activities: [Activity] = []
    /// A just-finished activity being announced below the notch, if any.
    @Published var alert: Activity?
    /// Transient volume or brightness indicator.
    @Published var hud: HUDState?
    @Published var nowPlaying: NowPlayingInfo?
    @Published var mediaStatus: FeatureStatus = .idle
    @Published var shelfItems: [ShelfItem] = []
    /// False when the shelf is switched off in settings: the strip is hidden
    /// and drops are ignored.
    @Published var isShelfEnabled = true
    /// Why the brightness indicator cannot work, when it cannot.
    @Published var brightnessStatus: FeatureStatus = .idle
    @Published var nextEvent: CalendarEvent?
    /// Start of day for every day with an event, from last month to two
    /// months ahead. The month grid draws a dot on these days.
    @Published var eventDays: Set<Date> = []
    @Published var calendarStatus: FeatureStatus = .idle

    // MARK: Open notch tabs

    /// What the open notch shows. Home is the original layout.
    enum OpenTab: Equatable {
        case home
        case terminal
        case monitor
        case clipboard
    }

    /// Kept while the notch closes, so it opens again where the user left it.
    @Published var openTab: OpenTab = .home
    /// True while the notch panel holds the keyboard for the terminal. The
    /// notch then stays open when the pointer leaves, until the user clicks
    /// somewhere else.
    @Published var isTerminalFocused = false

    /// Recent copies, newest first. Owned by `ClipboardStore`.
    @Published var clipboardItems: [ClipboardItem] = []
    /// False when clipboard history is switched off: no icon, no watching.
    @Published var isClipboardEnabled = true
    @Published var isMonitorEnabled = true
    /// Whether iNotch may read ~/Downloads.
    @Published var downloadsStatus: FeatureStatus = .idle
    /// The latest sample, while the monitor tab has been on screen.
    @Published var systemStats: SystemStats?
    /// Whether macOS lets iNotch read the clipboard in the background.
    @Published var clipboardStatus: FeatureStatus = .idle
    /// The internal battery, or nil on a Mac without one (or when switched off).
    @Published var battery: BatteryState?

    // MARK: Presentation

    /// Every state the shape can be in, from smallest to largest.
    enum Presentation: Equatable {
        /// Just the notch. Nothing to show.
        case closed
        /// The notch with small wings either side: a running activity, now
        /// playing, or the volume/brightness HUD.
        case compact
        /// A finished activity announced in a banner hanging below the notch.
        case alert
        /// Fully expanded, because the pointer hovers it or a file is dragged over it.
        case open
    }

    /// What the compact wings show, in priority order.
    enum CompactContent: Equatable {
        case hud(HUDState)
        case activity(Activity)
        case nowPlaying(NowPlayingInfo)
    }

    var presentation: Presentation {
        if isHovering || isDragHovering { return .open }
        if alert != nil { return .alert }
        if compactContent != nil { return .compact }
        return .closed
    }

    var isOpen: Bool { presentation == .open }

    /// The activity the compact pill follows: the most recently updated running one.
    var activeActivity: Activity? {
        activities.first(where: \.isRunning)
    }

    var compactContent: CompactContent? {
        if let hud { return .hud(hud) }
        if let activeActivity { return .activity(activeActivity) }
        if let nowPlaying, nowPlaying.isPlaying { return .nowPlaying(nowPlaying) }
        return nil
    }

    // MARK: Geometry per presentation

    let openSize = NotchTheme.Size.open

    /// The closed shape is the notch plus two small ears that flare out at the top.
    var closedSize: CGSize {
        CGSize(width: notchSize.width + 2 * NotchTheme.Size.ear, height: notchSize.height)
    }

    var compactSize: CGSize {
        CGSize(
            width: notchSize.width + 2 * (NotchTheme.Size.wing + NotchTheme.Size.ear),
            height: notchSize.height
        )
    }

    var alertSize: CGSize {
        CGSize(
            width: max(NotchTheme.Size.alertWidth, notchSize.width + 2 * NotchTheme.Size.ear),
            height: notchSize.height + NotchTheme.Size.alertExtraHeight
        )
    }

    var currentSize: CGSize {
        switch presentation {
        case .closed: return closedSize
        case .compact: return compactSize
        case .alert: return alertSize
        case .open: return openSize
        }
    }

    /// Radius of the small outward curves where the shape meets the screen edge.
    var topRadius: CGFloat {
        switch presentation {
        case .closed, .compact: return NotchTheme.Radius.earClosed
        case .alert, .open: return NotchTheme.Radius.earOpen
        }
    }

    /// Radius of the two bottom corners.
    var bottomRadius: CGFloat {
        switch presentation {
        case .closed: return NotchTheme.Radius.bottomClosed
        case .compact: return NotchTheme.Radius.bottomCompact
        case .alert: return NotchTheme.Radius.bottomAlert
        case .open: return NotchTheme.Radius.bottomOpen
        }
    }
}
