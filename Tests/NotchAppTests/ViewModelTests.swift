import Foundation
import NotchProtocol
import Testing
@testable import NotchCore

@Suite("View model presentation")
@MainActor
struct ViewModelTests {
    @Test("hover wins over everything, then alert, then compact content")
    func priority() {
        let model = NotchViewModel()
        #expect(model.presentation == .closed)

        model.nowPlaying = NowPlayingInfo(app: .music, title: "t", artist: "a", isPlaying: true)
        #expect(model.presentation == .compact)
        #expect(model.compactContent == .nowPlaying(model.nowPlaying!))

        let running = Activity(id: "x", title: "Build")
        model.activities = [running]
        #expect(model.compactContent == .activity(running))

        let hud = HUDState(kind: .volume, level: 0.5)
        model.hud = hud
        #expect(model.compactContent == .hud(hud))

        model.alert = Activity(id: "y", title: "Done", state: .succeeded)
        #expect(model.presentation == .alert)

        model.isHovering = true
        #expect(model.presentation == .open)
        #expect(model.currentSize == model.openSize)
    }

    @Test("paused media does not show a pill")
    func pausedMedia() {
        let model = NotchViewModel()
        model.nowPlaying = NowPlayingInfo(app: .spotify, title: "t", artist: "a", isPlaying: false)
        #expect(model.presentation == .closed)
    }
}
