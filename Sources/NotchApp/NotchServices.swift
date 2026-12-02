import Foundation

/// Creates and starts every feature service. One place to see what runs.
@MainActor
final class NotchServices {
    let model: NotchViewModel
    let activityStore: ActivityStore
    let activityServer: ActivityServer
    let nowPlaying: NowPlayingService
    let hud: HUDMonitor
    let shelf: ShelfStore
    let calendar: CalendarService

    init(model: NotchViewModel) {
        self.model = model
        activityStore = ActivityStore(model: model)
        activityServer = ActivityServer(store: activityStore)
        nowPlaying = NowPlayingService(model: model)
        hud = HUDMonitor(model: model)
        shelf = ShelfStore(model: model)
        calendar = CalendarService(model: model)
    }

    func start() {
        activityServer.start()
        nowPlaying.start()
        hud.start()
        shelf.start()
        calendar.start()
    }

    func stop() {
        activityServer.stop()
        nowPlaying.stop()
        hud.stop()
        calendar.stop()
    }
}
