import Combine
import Foundation
import SwiftUI

/// The user's choices, kept in UserDefaults so they survive a relaunch.
///
/// Each feature has one on/off switch under a stable key, so the settings
/// window and `defaults write com.notchapp.Notch <key> -bool false` set the
/// same value (the latter is read at the next launch). The services watch
/// `enabled` and start or stop themselves.
///
/// Swift note: `ObservableObject` plus `@Published` is what lets SwiftUI
/// views redraw when a value changes, the same mechanism the view model uses.
@MainActor
final class NotchSettings: ObservableObject {
    /// Every feature that can be switched off. Activities cannot: they are
    /// the reason the app exists.
    enum Feature: String, CaseIterable, Identifiable {
        case nowPlaying
        case volumeHUD
        case brightnessHUD
        case shelf
        case calendar
        case clipboard
        case battery
        case systemMonitor
        case downloads

        var id: String { rawValue }
        /// The UserDefaults key. `brightnessHUD` keeps the key the brightness
        /// monitor used before settings existed.
        var key: String { rawValue }

        var title: String {
            switch self {
            case .nowPlaying: return "Now playing"
            case .volumeHUD: return "Volume indicator"
            case .brightnessHUD: return "Brightness indicator"
            case .shelf: return "File shelf"
            case .calendar: return "Calendar"
            case .clipboard: return "Clipboard history"
            case .battery: return "Battery"
            case .systemMonitor: return "System monitor"
            case .downloads: return "Downloads"
            }
        }

        var detail: String {
            switch self {
            case .nowPlaying: return "Music and Spotify in the notch, with play controls and a seek bar."
            case .volumeHUD: return "A small level in the notch when the volume changes."
            case .brightnessHUD: return "A small level in the notch when you press the brightness keys."
            case .shelf: return "Drop files on the notch and drag them out again later."
            case .calendar: return "A month grid with a dot on the day of your next event."
            case .clipboard: return "The last 50 things you copied, in the top right of the notch. Kept in memory only; entries password managers mark as private are skipped."
            case .battery: return "Battery level in the top right of the open notch."
            case .systemMonitor: return "A tab next to the terminal with CPU, memory, storage, network speed and temperatures. Reads only while the tab is open."
            case .downloads: return "Browser downloads into ~/Downloads, with progress. Click a finished one to show it in Finder. macOS asks once for access to the folder."
            }
        }
    }

    static let shared = NotchSettings()

    /// On or off for every feature. Written through to defaults on change.
    @Published private(set) var enabled: [Feature: Bool]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var enabled: [Feature: Bool] = [:]
        for feature in Feature.allCases {
            // Missing means never touched, which means on.
            enabled[feature] = defaults.object(forKey: feature.key) == nil ? true : defaults.bool(forKey: feature.key)
        }
        self.enabled = enabled
    }

    func isEnabled(_ feature: Feature) -> Bool {
        enabled[feature] ?? true
    }

    func set(_ feature: Feature, enabled isOn: Bool) {
        guard isEnabled(feature) != isOn else { return }
        enabled[feature] = isOn
        defaults.set(isOn, forKey: feature.key)
        NotchLog.debug("settings", "\(feature.rawValue) \(isOn ? "on" : "off")")
    }

    /// A two way connection for a SwiftUI `Toggle`.
    func binding(for feature: Feature) -> Binding<Bool> {
        Binding(
            get: { [weak self] in self?.isEnabled(feature) ?? true },
            set: { [weak self] isOn in self?.set(feature, enabled: isOn) }
        )
    }
}
