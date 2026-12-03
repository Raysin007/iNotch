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
        #expect(filter.lastReading == 0.5)
    }

    @Test("changes below the step threshold are ignored")
    func smallChanges() {
        var filter = BrightnessChangeFilter()
        _ = filter.register(0.5)
        #expect(filter.register(0.503) == false)
        #expect(filter.register(0.497) == false)
        #expect(filter.register(0.508) == false)
    }

    @Test("a key sized step is reported, coarse and fine")
    func keySteps() {
        var filter = BrightnessChangeFilter()
        _ = filter.register(0.5)
        #expect(filter.register(0.5625) == true)
        #expect(filter.register(0.5625 + 0.015625) == true)
        #expect(filter.register(0.5) == true)
    }

    @Test("every reading becomes the baseline, so slow drift never adds up")
    func drift() {
        var filter = BrightnessChangeFilter()
        _ = filter.register(0.5)
        // Auto-brightness: forty tiny steps add up to twelve percent in all.
        var level = 0.5
        for _ in 0..<40 {
            level += 0.003
            #expect(filter.register(level) == false)
        }
        #expect(filter.lastReading == level)
        // A key press from the drifted level still shows.
        #expect(filter.register(level + 0.0625) == true)
    }

    @Test("a steady reading after a step is not reported again")
    func steady() {
        var filter = BrightnessChangeFilter()
        _ = filter.register(0.5)
        #expect(filter.register(0.5625) == true)
        #expect(filter.register(0.5625) == false)
        #expect(filter.register(0.5625) == false)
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

        // Generous, because other suites keep the main actor busy in parallel.
        try await Task.sleep(for: .milliseconds(600))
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
