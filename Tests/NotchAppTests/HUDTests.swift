import Foundation
import Testing
@testable import NotchCore

@Suite("HUD state symbols")
struct HUDStateTests {
    @Test("volume picks the speaker symbol by level", arguments: [
        (0.0, "speaker.slash.fill"),
        (0.001, "speaker.slash.fill"),
        (0.1, "speaker.wave.1.fill"),
        (0.339, "speaker.wave.1.fill"),
        (0.34, "speaker.wave.2.fill"),
        (0.669, "speaker.wave.2.fill"),
        (0.67, "speaker.wave.3.fill"),
        (1.0, "speaker.wave.3.fill"),
    ])
    func volumeSymbols(level: Double, symbol: String) {
        #expect(HUDState(kind: .volume, level: level).symbolName == symbol)
    }

    @Test("muted always shows the slashed speaker")
    func muted() {
        #expect(HUDState(kind: .volume, level: 0.9, isMuted: true).symbolName == "speaker.slash.fill")
    }

    @Test("brightness switches symbol at half", arguments: [
        (0.0, "sun.min.fill"),
        (0.49, "sun.min.fill"),
        (0.5, "sun.max.fill"),
        (1.0, "sun.max.fill"),
    ])
    func brightnessSymbols(level: Double, symbol: String) {
        #expect(HUDState(kind: .brightness, level: level).symbolName == symbol)
    }
}

@Suite("Brightness change filter")
struct BrightnessChangeFilterTests {
    @Test("the first reading only sets the baseline")
    func baseline() {
        var filter = BrightnessChangeFilter()
        #expect(filter.register(0.5) == false)
        #expect(filter.lastReported == 0.5)
    }

    @Test("changes of half a percent or less are ignored")
    func smallChanges() {
        var filter = BrightnessChangeFilter()
        _ = filter.register(0.5)
        #expect(filter.register(0.503) == false)
        #expect(filter.register(0.497) == false)
        #expect(filter.register(0.504) == false)
        #expect(filter.lastReported == 0.5)
    }

    @Test("a change above the threshold is reported and becomes the new baseline")
    func largeChange() {
        var filter = BrightnessChangeFilter()
        _ = filter.register(0.5)
        #expect(filter.register(0.5625) == true)
        #expect(filter.lastReported == 0.5625)
        #expect(filter.register(0.56) == false)
        #expect(filter.register(0.4) == true)
    }

    @Test("slow drift adds up and is reported once it crosses the threshold")
    func drift() {
        var filter = BrightnessChangeFilter()
        _ = filter.register(0.5)
        #expect(filter.register(0.503) == false)
        #expect(filter.register(0.506) == true)
    }
}

@Suite("HUD monitor")
@MainActor
struct HUDMonitorTests {
    @Test("shows the state and clears it after the delay")
    func showAndClear() async throws {
        let model = NotchViewModel()
        let monitor = HUDMonitor(model: model, clearAfter: .milliseconds(50))

        monitor.show(HUDState(kind: .volume, level: 0.4))
        #expect(model.hud == HUDState(kind: .volume, level: 0.4))

        try await Task.sleep(for: .milliseconds(200))
        #expect(model.hud == nil)
    }

    @Test("a second change restarts the clear timer")
    func restart() async throws {
        let model = NotchViewModel()
        let monitor = HUDMonitor(model: model, clearAfter: .milliseconds(120))

        monitor.show(HUDState(kind: .volume, level: 0.4))
        try await Task.sleep(for: .milliseconds(80))
        monitor.show(HUDState(kind: .volume, level: 0.5))
        try await Task.sleep(for: .milliseconds(80))
        // 160 ms after the first change, but only 80 ms after the second.
        #expect(model.hud == HUDState(kind: .volume, level: 0.5))

        try await Task.sleep(for: .milliseconds(200))
        #expect(model.hud == nil)
    }
}
