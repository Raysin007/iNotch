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

/// Polls the main display's brightness and reports changes that look like a
/// key press, not like the system adjusting the level on its own.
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

/// Decides which brightness readings are worth showing.
///
/// The first reading only sets the baseline. After that a reading counts when
/// it moved at least `stepThreshold` from the reading just before it. Every
/// reading becomes the new baseline, reported or not, so a slow drift never
/// adds up to a change: macOS auto-brightness moves the level in many tiny
/// steps as the room light changes, and those must not show the HUD. A key
/// press moves the level by 1/16 (or 1/64 with Option and Shift held), which
/// is well above the threshold, so it still shows at once. Pure, so it is easy
/// to test.
struct BrightnessChangeFilter: Equatable {
    /// 1.2 percent. The fine key step is about 1.56 percent, so it still passes.
    var stepThreshold: Double = 0.012
    private(set) var lastReading: Double?

    /// Swift note: `mutating` marks a method that changes the struct's own
    /// fields. Structs are value types, so Swift makes that explicit.
    mutating func register(_ value: Double) -> Bool {
        // Swift note: `defer` runs its block when the function returns, after
        // the return value is computed, so `last` below still sees the old value.
        defer { lastReading = value }
        guard let last = lastReading else { return false }
        return abs(value - last) >= stepThreshold
    }
}
