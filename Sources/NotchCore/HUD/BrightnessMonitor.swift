import CoreGraphics
import Foundation

// PRIVATE FRAMEWORK. This file is the only place in the app that touches one.
//
// There is no public API for the built-in display's brightness on Apple
// Silicon (research note 7). DisplayServices.framework is private: Apple does
// not document it and may change or remove it in any macOS update. If that
// happens, this monitor logs once and turns itself off for the run; nothing
// else in the app depends on it. The user can also switch it off with
// `defaults write com.notchapp brightnessHUD -bool false` (the key is read
// from the standard user defaults, so the domain is the running app's).

/// Polls the main display's brightness and reports changes above a threshold.
@MainActor
final class BrightnessMonitor {
    /// Called with the new level 0...1.
    var onChange: ((Double) -> Void)?

    static let defaultsKey = "brightnessHUD"
    static let pollInterval: Duration = .milliseconds(250)

    /// Swift note: `@convention(c)` tells Swift this is a plain C function
    /// pointer, which is what `dlsym` gives back.
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private var getBrightness: GetBrightness?
    private var loop: Task<Void, Never>?
    private var filter = BrightnessChangeFilter()

    /// True unless the user turned the brightness HUD off in defaults.
    static var isEnabledInDefaults: Bool {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: defaultsKey) != nil else { return true }
        return defaults.bool(forKey: defaultsKey)
    }

    func start() {
        guard loop == nil else { return }
        guard let function = Self.loadFunction() else {
            NotchLog.error("hud", "DisplayServicesGetBrightness is missing; brightness HUD is off for this run")
            return
        }
        getBrightness = function

        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.poll()
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    private func poll() {
        guard let getBrightness else {
            stop()
            return
        }
        var value: Float = 0
        let status = getBrightness(CGMainDisplayID(), &value)
        guard status == 0 else {
            NotchLog.error("hud", "DisplayServicesGetBrightness returned \(status); brightness HUD is off for this run")
            self.getBrightness = nil
            stop()
            return
        }
        if filter.register(Double(value)) {
            onChange?(Double(value))
        }
    }

    /// Opens the private framework and looks up the one function we use.
    private static func loadFunction() -> GetBrightness? {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_LAZY) else { return nil }
        guard let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        // Swift note: `unsafeBitCast` reinterprets the raw pointer as the C
        // function type. There is no check; the signature in the typealias
        // must match what the framework really exports.
        return unsafeBitCast(symbol, to: GetBrightness.self)
    }
}

/// Decides which brightness readings are worth showing. The first reading only
/// sets the baseline; later ones count when they moved more than half a percent
/// from the last reported value. Pure, so it is easy to test.
struct BrightnessChangeFilter: Equatable {
    var threshold: Double = 0.005
    private(set) var lastReported: Double?

    /// Swift note: `mutating` marks a method that changes the struct's own
    /// fields. Structs are value types, so Swift makes that explicit.
    mutating func register(_ value: Double) -> Bool {
        guard let last = lastReported else {
            lastReported = value
            return false
        }
        guard abs(value - last) > threshold else { return false }
        lastReported = value
        return true
    }
}
