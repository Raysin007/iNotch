import Combine
import Foundation

/// Creates every feature service and runs the ones the settings allow. One
/// place to see what runs. Activities always run; the rest follow
/// `NotchSettings` and start or stop when a switch changes.
@MainActor
final class NotchServices {
    let model: NotchViewModel
    let settings: NotchSettings
    let activityStore: ActivityStore
    let activityServer: ActivityServer
    let nowPlaying: NowPlayingService
    let hud: HUDMonitor
    let shelf: ShelfStore
    let calendar: CalendarService
    let clipboard: ClipboardStore
    let battery: BatteryMonitor
    let systemMonitor: SystemMonitor
    let downloads: DownloadsWatcher

    private var running: Set<NotchSettings.Feature> = []
    private var settingsWatch: AnyCancellable?

    init(model: NotchViewModel, settings: NotchSettings? = nil) {
        self.model = model
        self.settings = settings ?? .shared
        activityStore = ActivityStore(model: model)
        activityServer = ActivityServer(store: activityStore)
        nowPlaying = NowPlayingService(model: model)
        hud = HUDMonitor(model: model)
        shelf = ShelfStore(model: model)
        calendar = CalendarService(model: model)
        clipboard = ClipboardStore(model: model)
        battery = BatteryMonitor(model: model)
        systemMonitor = SystemMonitor(model: model)
        downloads = DownloadsWatcher(model: model, store: activityStore)
    }

    func start() {
        activityServer.start()
        apply(settings.enabled)
        // Swift note: `sink` subscribes to a Combine publisher; `$enabled` is
        // the publisher behind the `@Published` property. `dropFirst` skips
        // the current value, which `apply` above already handled.
        settingsWatch = settings.$enabled.dropFirst().sink { [weak self] enabled in
            self?.apply(enabled)
        }
    }

    func stop() {
        settingsWatch = nil
        activityServer.stop()
        for feature in running { setRunning(feature, false) }
    }

    private func apply(_ enabled: [NotchSettings.Feature: Bool]) {
        for feature in NotchSettings.Feature.allCases {
            let wanted = enabled[feature] ?? true
            if wanted != running.contains(feature) {
                setRunning(feature, wanted)
            }
        }
    }

    /// Starts or stops one feature and clears what it showed when stopping,
    /// so nothing stale stays on screen.
    private func setRunning(_ feature: NotchSettings.Feature, _ on: Bool) {
        if on { running.insert(feature) } else { running.remove(feature) }
        switch feature {
        case .nowPlaying:
            if on {
                nowPlaying.start()
            } else {
                nowPlaying.stop()
                model.nowPlaying = nil
                model.mediaStatus = .idle
            }
        case .volumeHUD:
            hud.setVolumeEnabled(on)
        case .brightnessHUD:
            hud.setBrightnessEnabled(on)
        case .shelf:
            model.isShelfEnabled = on
            if on {
                shelf.start()
            } else {
                // The list on disk is kept; only the strip goes away.
                model.shelfItems = []
            }
        case .calendar:
            if on {
                calendar.start()
            } else {
                calendar.stop()
                model.nextEvent = nil
                model.eventDays = []
                model.calendarStatus = .idle
            }
        case .clipboard:
            model.isClipboardEnabled = on
            if on {
                clipboard.start()
            } else {
                clipboard.stop()
                if model.openTab == .clipboard { model.openTab = .home }
            }
        case .battery:
            if on { battery.start() } else { battery.stop() }
        case .downloads:
            if on { downloads.start() } else { downloads.stop() }
        case .systemMonitor:
            model.isMonitorEnabled = on
            if on {
                systemMonitor.start()
            } else {
                systemMonitor.stop()
                if model.openTab == .monitor { model.openTab = .home }
            }
        }
    }
}
