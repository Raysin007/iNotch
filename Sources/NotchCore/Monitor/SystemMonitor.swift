import Foundation

/// What the monitor tab shows. Every value is optional because any one
/// reading can fail on its own.
struct SystemStats: Equatable {
    var cpuUsage: Double?
    var memoryUsed: UInt64?
    var memoryTotal: UInt64
    var storageUsed: UInt64?
    var storageTotal: UInt64?
    var downloadSpeed: Double?
    var uploadSpeed: Double?
    var cpuTemperature: Double?
    var storageTemperature: Double?
    var batteryTemperature: Double?
    var thermalState: ProcessInfo.ThermalState
    /// Recent CPU use and download speed, oldest first, for the small graphs.
    var cpuHistory: [Double] = []
    var downloadHistory: [Double] = []
    var uploadHistory: [Double] = []

    var memoryFraction: Double? {
        guard let used = memoryUsed, memoryTotal > 0 else { return nil }
        return Double(used) / Double(memoryTotal)
    }

    var storageFraction: Double? {
        guard let used = storageUsed, let total = storageTotal, total > 0 else { return nil }
        return Double(used) / Double(total)
    }
}

/// Samples CPU, memory, storage, network and temperatures.
///
/// It only samples while the monitor tab is on screen: the tab's view calls
/// `sample()` once a second and stops when it disappears, so a closed notch
/// costs nothing. CPU use and network speed need two readings, so they show
/// from the second sample on.
@MainActor
final class SystemMonitor {
    static weak var active: SystemMonitor?

    /// How many samples the small graphs keep: one minute at one a second.
    static let historyLength = 60
    static let interval: TimeInterval = 1

    private let model: NotchViewModel
    private let now: () -> Date
    private var previousCPU: SystemReadings.CPUTicks?
    private var previousNetwork: (bytes: SystemReadings.NetworkBytes, at: Date)?
    /// Created on first use, because it walks every sensor once.
    private lazy var sensors: TemperatureSensors? = TemperatureSensors()

    init(model: NotchViewModel, now: @escaping () -> Date = Date.init) {
        self.model = model
        self.now = now
    }

    func start() {
        Self.active = self
    }

    func stop() {
        if Self.active === self { Self.active = nil }
        model.systemStats = nil
        previousCPU = nil
        previousNetwork = nil
    }

    func sample() {
        let date = now()
        var stats = model.systemStats ?? SystemStats(memoryTotal: SystemReadings.physicalMemory, thermalState: .nominal)

        if let ticks = SystemReadings.cpuTicks() {
            if let previousCPU, let usage = SystemMath.cpuUsage(from: previousCPU, to: ticks) {
                stats.cpuUsage = usage
                stats.cpuHistory = Self.appending(usage, to: stats.cpuHistory)
            }
            previousCPU = ticks
        }

        stats.memoryUsed = SystemReadings.memoryPages().map(SystemMath.memoryUsed)

        if let disk = SystemReadings.storage() {
            stats.storageTotal = disk.total
            stats.storageUsed = disk.total > disk.available ? disk.total - disk.available : 0
        }

        if let bytes = SystemReadings.networkBytes() {
            if let previous = previousNetwork {
                let seconds = date.timeIntervalSince(previous.at)
                let down = SystemMath.rate(from: previous.bytes.received, to: bytes.received, seconds: seconds)
                let up = SystemMath.rate(from: previous.bytes.sent, to: bytes.sent, seconds: seconds)
                stats.downloadSpeed = down
                stats.uploadSpeed = up
                stats.downloadHistory = Self.appending(down, to: stats.downloadHistory)
                stats.uploadHistory = Self.appending(up, to: stats.uploadHistory)
            }
            previousNetwork = (bytes, date)
        }

        let readings = sensors?.read() ?? []
        stats.cpuTemperature = TemperatureSummary.cpu(readings)
        stats.storageTemperature = TemperatureSummary.storage(readings)
        stats.batteryTemperature = TemperatureSummary.battery(readings)
        stats.thermalState = ProcessInfo.processInfo.thermalState

        model.systemStats = stats
    }

    static func appending(_ value: Double, to history: [Double]) -> [Double] {
        Array((history + [value]).suffix(historyLength))
    }
}
