import Foundation

/// Reads the Mac's temperature sensors.
///
/// PRIVATE API, kept in this one file: macOS has no public API for CPU
/// temperature on Apple Silicon. The sensors are reachable through the
/// IOHIDEventSystemClient functions in IOKit, which are exported but not in
/// the public headers, so they are looked up at run time with `dlsym`. If
/// Apple removes or changes them, `read()` returns no readings and the
/// monitor falls back to the public thermal state
/// (https://developer.apple.com/documentation/foundation/processinfo/thermalstate).
/// No permission is needed.
@MainActor
final class TemperatureSensors {
    /// One sensor, by the name the hardware gives it, such as "PMU tdie3".
    struct Reading: Equatable {
        var name: String
        var celsius: Double
    }

    private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatching = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEvent = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias GetFloatValue = @convention(c) (AnyObject, Int32) -> Double

    /// From IOHIDEventTypes.h in Apple's open source IOHIDFamily.
    private static let temperatureEvent: Int64 = 15
    private static let temperatureField = Int32(15 << 16)

    private let copyProperty: CopyProperty
    private let copyEvent: CopyEvent
    private let getFloat: GetFloatValue
    /// The sensors belong to the client, so the client has to live as long
    /// as they are read. Releasing it frees them, and reading one then crashes.
    private let client: AnyObject
    private let services: [AnyObject]

    /// Nil when the private functions are missing.
    init?() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        // Swift note: `dlsym` returns an untyped pointer; `unsafeBitCast`
        // gives it the C function type declared above.
        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            guard let pointer = dlsym(handle, name) else { return nil }
            return unsafeBitCast(pointer, to: type)
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", as: CreateClient.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let getFloat = symbol("IOHIDEventGetFloatValue", as: GetFloatValue.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue()
        else { return nil }

        // Usage page 0xff00, usage 5: Apple's vendor page for temperature sensors.
        _ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        guard let list = copyServices(client)?.takeRetainedValue() as? [AnyObject], !list.isEmpty else { return nil }
        self.copyProperty = copyProperty
        self.copyEvent = copyEvent
        self.getFloat = getFloat
        self.client = client
        self.services = list
    }

    func read() -> [Reading] {
        services.compactMap { service in
            guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  let event = copyEvent(service, Self.temperatureEvent, 0, 0)?.takeRetainedValue()
            else { return nil }
            return Reading(name: name, celsius: getFloat(event, Self.temperatureField))
        }
    }
}

/// Which sensors mean what. The names are what Apple Silicon Macs report;
/// Intel Macs and future chips may differ, in which case a value stays empty.
enum TemperatureSummary {
    /// The hottest CPU die sensor ("PMU tdie1", "PMU2 tdie4" and so on).
    static func cpu(_ readings: [TemperatureSensors.Reading]) -> Double? {
        readings.filter { $0.name.contains("tdie") && plausible($0.celsius) }.map(\.celsius).max()
    }

    /// The SSD ("NAND CH0 temp").
    static func storage(_ readings: [TemperatureSensors.Reading]) -> Double? {
        readings.filter { $0.name.hasPrefix("NAND") && plausible($0.celsius) }.map(\.celsius).max()
    }

    /// The battery ("gas gauge battery").
    static func battery(_ readings: [TemperatureSensors.Reading]) -> Double? {
        readings.filter { $0.name.localizedCaseInsensitiveContains("battery") && plausible($0.celsius) }.map(\.celsius).max()
    }

    /// Some sensors report calibration values like -22 or 0. A real part of a
    /// running Mac is between room temperature and its throttling limit.
    static func plausible(_ celsius: Double) -> Bool {
        celsius > 5 && celsius < 130
    }
}
