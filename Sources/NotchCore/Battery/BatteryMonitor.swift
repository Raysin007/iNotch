import Foundation
import IOKit.ps

/// The Mac's battery, for the corner of the open notch.
struct BatteryState: Equatable {
    /// 0...1
    var level: Double
    var isCharging: Bool
    /// Plugged in, whether or not it is charging (a full battery on power).
    var isOnPower: Bool
    /// Minutes until empty or full, when macOS has an estimate.
    var minutesRemaining: Int?

    var percent: Int { Int((level * 100).rounded()) }
    var isLow: Bool { !isOnPower && level <= 0.2 }

    /// Builds the state from one IOKit power source description, or nil when
    /// it is not the internal battery. Pure, so it is easy to test.
    static func from(description: [String: Any]) -> BatteryState? {
        guard description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              description[kIOPSIsPresentKey] as? Bool ?? true,
              let current = description[kIOPSCurrentCapacityKey] as? Int,
              let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
        else { return nil }

        let charging = description[kIOPSIsChargingKey] as? Bool ?? false
        let onPower = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        let minutesKey = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
        // -1 means macOS is still working the estimate out.
        let minutes = (description[minutesKey] as? Int).flatMap { $0 > 0 ? $0 : nil }
        return BatteryState(
            level: min(max(Double(current) / Double(maximum), 0), 1),
            isCharging: charging,
            isOnPower: onPower,
            minutesRemaining: minutes
        )
    }
}

/// Reads the battery through IOKit's power source API, which is public and
/// needs no permission
/// (https://developer.apple.com/documentation/iokit/iopowersources_h), and
/// updates the model whenever macOS reports a change.
@MainActor
final class BatteryMonitor {
    let model: NotchViewModel
    private var source: CFRunLoopSource?

    init(model: NotchViewModel) {
        self.model = model
    }

    func start() {
        guard source == nil else { return }
        refresh()

        // Swift note: IOKit calls a plain C function, which cannot capture
        // `self`. The usual trick is to pass `self` as an opaque pointer
        // (`Unmanaged`) and turn it back into the object inside the callback.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let created = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }, context)?.takeRetainedValue() else {
            NotchLog.error("battery", "could not watch power source changes")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), created, .defaultMode)
        source = created
    }

    func stop() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        source = nil
        model.battery = nil
    }

    /// Reads every power source and keeps the internal battery, if any.
    func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            model.battery = nil
            return
        }
        let state = list.lazy
            .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .compactMap(BatteryState.from(description:))
            .first
        if model.battery != state {
            model.battery = state
        }
    }
}
