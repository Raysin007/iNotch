import Foundation
import Testing
@testable import NotchCore

@Suite("Settings")
@MainActor
struct SettingsTests {
    /// A throwaway defaults domain so tests never touch the real settings.
    private func makeDefaults() -> UserDefaults {
        let name = "test.notch.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("everything is on until the user says otherwise")
    func defaultsOn() {
        let settings = NotchSettings(defaults: makeDefaults())
        for feature in NotchSettings.Feature.allCases {
            #expect(settings.isEnabled(feature), Comment(rawValue: feature.rawValue))
        }
    }

    @Test("a switch is written through and read back by a new instance")
    func persistence() {
        let defaults = makeDefaults()
        let settings = NotchSettings(defaults: defaults)
        settings.set(.calendar, enabled: false)
        #expect(!settings.isEnabled(.calendar))
        #expect(defaults.object(forKey: "calendar") != nil)

        let again = NotchSettings(defaults: defaults)
        #expect(!again.isEnabled(.calendar))
        #expect(again.isEnabled(.shelf))
    }

    @Test("the old brightnessHUD defaults key still turns the indicator off")
    func legacyKey() {
        let defaults = makeDefaults()
        defaults.set(false, forKey: "brightnessHUD")
        let settings = NotchSettings(defaults: defaults)
        #expect(!settings.isEnabled(.brightnessHUD))
        #expect(settings.isEnabled(.volumeHUD))
    }

    @Test("the binding for a toggle reads and writes the same switch")
    func binding() {
        let settings = NotchSettings(defaults: makeDefaults())
        let binding = settings.binding(for: .nowPlaying)
        #expect(binding.wrappedValue)
        binding.wrappedValue = false
        #expect(!settings.isEnabled(.nowPlaying))
        #expect(!binding.wrappedValue)
    }

    @Test("turning the brightness indicator on and off reports its status")
    func brightnessStatus() {
        let model = NotchViewModel()
        let monitor = HUDMonitor(model: model, clearAfter: .seconds(1))
        monitor.setBrightnessEnabled(true)
        // On a Mac the private function loads; elsewhere the hint is shown.
        // Either way the status is no longer idle.
        #expect(model.brightnessStatus != .idle)
        monitor.setBrightnessEnabled(false)
        #expect(model.brightnessStatus == .idle)
        monitor.stop()
    }
}
