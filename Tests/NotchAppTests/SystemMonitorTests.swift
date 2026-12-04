import Foundation
import Testing
@testable import NotchCore

@Suite("System monitor maths")
@MainActor
struct SystemMathTests {
    typealias Ticks = SystemReadings.CPUTicks

    @Test("CPU use is busy ticks over all ticks between two readings")
    func cpuUsage() {
        let old = Ticks(user: 100, system: 50, idle: 800, nice: 0)
        let new = Ticks(user: 160, system: 70, idle: 900, nice: 20)
        // busy 60 + 20 + 20 = 100, idle 100
        #expect(SystemMath.cpuUsage(from: old, to: new) == 0.5)
        #expect(SystemMath.cpuUsage(from: old, to: old) == nil)
    }

    @Test("speeds are bytes per second, and a counter that went down is no traffic")
    func rate() {
        #expect(SystemMath.rate(from: 1_000, to: 3_000, seconds: 2) == 1_000)
        #expect(SystemMath.rate(from: 5_000, to: 100, seconds: 1) == 0)
        #expect(SystemMath.rate(from: 0, to: 100, seconds: 0) == 0)
    }

    @Test("memory used is app memory plus wired plus compressed")
    func memoryUsed() {
        let pages = SystemReadings.MemoryPages(pageSize: 16_384, internalPages: 1_000, purgeablePages: 200, wiredPages: 300, compressedPages: 100)
        #expect(SystemMath.memoryUsed(pages) == 1_200 * 16_384)
        let morePurgeable = SystemReadings.MemoryPages(pageSize: 4, internalPages: 10, purgeablePages: 50, wiredPages: 1, compressedPages: 1)
        #expect(SystemMath.memoryUsed(morePurgeable) == 8)
    }

    @Test("sizes and speeds read like Finder and Activity Monitor")
    func text() {
        #expect(MonitorText.bytes(512) == "512 B")
        #expect(MonitorText.bytes(2_400_000_000) == "2.4 GB")
        #expect(MonitorText.bytes(512_000_000_000) == "512 GB")
        #expect(MonitorText.memory(24 * 1024 * 1024 * 1024) == "24 GB")
        #expect(MonitorText.memory(14_500_000_000) == "14 GB")
        #expect(MonitorText.speed(0) == "0 B/s")
        #expect(MonitorText.speed(850_000) == "850 KB/s")
        #expect(MonitorText.speed(12_345_678) == "12 MB/s")
        #expect(MonitorText.speed(1_234_567) == "1.2 MB/s")
        #expect(MonitorText.bytes(2_000) == "2 KB")
        #expect(MonitorText.percent(0.426) == "43%")
        #expect(MonitorText.percent(1.4) == "100%")
        #expect(MonitorText.temperature(48.6) == "49°C")
    }

    @Test("temperatures: hottest CPU die, the SSD, the battery, and no calibration values")
    func temperatures() {
        let readings: [TemperatureSensors.Reading] = [
            .init(name: "PMU tdie1", celsius: 41.2),
            .init(name: "PMU2 tdie7", celsius: 47.9),
            .init(name: "PMU tdev1", celsius: -22.1),
            .init(name: "PMU tcal", celsius: 51.8),
            .init(name: "NAND CH0 temp", celsius: 33),
            .init(name: "gas gauge battery", celsius: 30.5),
            .init(name: "PMU tdie9", celsius: 0),
        ]
        #expect(TemperatureSummary.cpu(readings) == 47.9)
        #expect(TemperatureSummary.storage(readings) == 33)
        #expect(TemperatureSummary.battery(readings) == 30.5)
        #expect(TemperatureSummary.cpu([]) == nil)
    }

    @Test("graphs keep the last minute and fill in from the right")
    func history() {
        var history: [Double] = []
        for value in 0..<70 { history = SystemMonitor.appending(Double(value), to: history) }
        #expect(history.count == SystemMonitor.historyLength)
        #expect(history.first == 10)
        let points = Sparkline.points(values: [0, 1], maximum: 1, size: CGSize(width: 100, height: 10), slots: 11)
        #expect(points == [CGPoint(x: 90, y: 10), CGPoint(x: 100, y: 0)])
        #expect(Sparkline.points(values: [1], maximum: 1, size: CGSize(width: 100, height: 10), slots: 11).isEmpty)
    }
}

@Suite("System monitor on this Mac")
@MainActor
struct SystemMonitorLiveTests {
    @Test("the readers return sensible numbers")
    func readers() throws {
        let ticks = try #require(SystemReadings.cpuTicks())
        #expect(ticks.idle > 0)
        let used = SystemMath.memoryUsed(try #require(SystemReadings.memoryPages()))
        #expect(used > 0 && used < SystemReadings.physicalMemory)
        let disk = try #require(SystemReadings.storage())
        #expect(disk.total > 0 && disk.available <= disk.total)
        #expect(SystemReadings.networkBytes() != nil)
    }

    @Test("the temperature sensors can be read again and again, or are missing on this Mac")
    func sensors() {
        guard let sensors = TemperatureSensors() else { return }
        for _ in 0..<3 {
            for reading in sensors.read() where reading.name.contains("tdie") {
                #expect(reading.celsius > -50 && reading.celsius < 150)
            }
        }
    }

    @Test("two samples give CPU use, memory, storage and network speed; stop clears them")
    func samples() async throws {
        let model = NotchViewModel()
        let monitor = SystemMonitor(model: model)
        monitor.start()
        monitor.sample()
        #expect(model.systemStats?.cpuUsage == nil)
        try await Task.sleep(nanoseconds: 300_000_000)
        monitor.sample()
        let stats = try #require(model.systemStats)
        #expect(stats.cpuUsage.map { (0...1).contains($0) } == true)
        #expect(stats.memoryFraction.map { $0 > 0 && $0 < 1 } == true)
        #expect(stats.storageFraction.map { $0 > 0 && $0 < 1 } == true)
        #expect(stats.downloadSpeed != nil)
        #expect(stats.cpuHistory.count == 1)
        if let celsius = stats.cpuTemperature { #expect(TemperatureSummary.plausible(celsius)) }
        monitor.stop()
        #expect(model.systemStats == nil)
        #expect(SystemMonitor.active == nil)
    }
}
