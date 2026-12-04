import Darwin
import Foundation

/// Raw counters read from the kernel. Each reader is a plain function so the
/// monitor can call it on a timer; the maths that turns two readings into a
/// percentage or a speed lives in `SystemMath`, where tests can reach it.
///
/// All of these are public APIs and need no permission:
/// - CPU: `host_statistics` with `HOST_CPU_LOAD_INFO`
///   (https://developer.apple.com/documentation/kernel/1502546-host_statistics)
/// - Memory: `host_statistics64` with `HOST_VM_INFO64`, total from `sysctl hw.memsize`
/// - Storage: `URLResourceKey.volumeAvailableCapacityForImportantUsageKey`
///   (https://developer.apple.com/documentation/foundation/urlresourcekey/volumeavailablecapacityforimportantusagekey)
/// - Network: `sysctl` with `NET_RT_IFLIST2`, whose `if_data64` has 64 bit
///   byte counters (see net/if.h and net/route.h in the macOS SDK)
enum SystemReadings {
    /// Swift note: `mach_host_self()` hands out a new port right on every
    /// call, so it is fetched once and kept.
    private static let host = mach_host_self()

    /// Ticks the CPUs spent in each state since boot, summed over all cores.
    struct CPUTicks: Equatable {
        var user: UInt64
        var system: UInt64
        var idle: UInt64
        var nice: UInt64
    }

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        // Swift note: C APIs that fill a struct take a pointer to it.
        // `withUnsafeMutablePointer` lends one for the length of the closure,
        // and `withMemoryRebound` lets the C side see it as an int array.
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        return CPUTicks(
            user: UInt64(ticks.0), // CPU_STATE_USER
            system: UInt64(ticks.1), // CPU_STATE_SYSTEM
            idle: UInt64(ticks.2), // CPU_STATE_IDLE
            nice: UInt64(ticks.3) // CPU_STATE_NICE
        )
    }

    /// Page counts that make up "Memory Used" in Activity Monitor.
    struct MemoryPages: Equatable {
        var pageSize: UInt64
        var internalPages: UInt64
        var purgeablePages: UInt64
        var wiredPages: UInt64
        var compressedPages: UInt64
    }

    static func memoryPages() -> MemoryPages? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        host_page_size(host, &pageSize)
        return MemoryPages(
            pageSize: UInt64(pageSize),
            internalPages: UInt64(stats.internal_page_count),
            purgeablePages: UInt64(stats.purgeable_count),
            wiredPages: UInt64(stats.wire_count),
            compressedPages: UInt64(stats.compressor_page_count)
        )
    }

    static var physicalMemory: UInt64 { ProcessInfo.processInfo.physicalMemory }

    /// Total and free bytes of the startup disk. "Free" counts space macOS
    /// can clear on demand (caches, purgeable files), as Finder does.
    static func storage(at url: URL = URL(fileURLWithPath: "/")) -> (total: UInt64, available: UInt64)? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return (UInt64(total), UInt64(max(available, 0)))
    }

    /// Bytes received and sent since boot, summed over the Wi-Fi and Ethernet
    /// interfaces. Loopback and VPN tunnels are left out so traffic is not
    /// counted twice.
    struct NetworkBytes: Equatable {
        var received: UInt64
        var sent: UInt64
    }

    static func networkBytes() -> NetworkBytes? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }

        var totals = NetworkBytes(received: 0, sent: 0)
        buffer.withUnsafeBytes { raw in
            var offset = 0
            // The buffer is a run of messages of different sizes, each saying
            // how long it is. Only RTM_IFINFO2 ones describe an interface.
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let size = Int(header.ifm_msglen)
                guard size > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let isLoopback = info.ifm_flags & IFF_LOOPBACK != 0
                    if !isLoopback, Int32(info.ifm_data.ifi_type) == IFT_ETHER {
                        totals.received &+= info.ifm_data.ifi_ibytes
                        totals.sent &+= info.ifm_data.ifi_obytes
                    }
                }
                offset += size
            }
        }
        return totals
    }
}

/// Turns two readings into what the monitor shows. Pure, so tests can feed it
/// made up numbers.
enum SystemMath {
    /// Share of time the CPUs were busy between two readings, 0 to 1.
    static func cpuUsage(from old: SystemReadings.CPUTicks, to new: SystemReadings.CPUTicks) -> Double? {
        let busy = delta(old.user, new.user) + delta(old.system, new.system) + delta(old.nice, new.nice)
        let total = busy + delta(old.idle, new.idle)
        guard total > 0 else { return nil }
        return Double(busy) / Double(total)
    }

    /// Bytes per second between two counter readings. A counter that went
    /// down (an interface was reset) counts as no traffic, not a huge spike.
    static func rate(from old: UInt64, to new: UInt64, seconds: TimeInterval) -> Double {
        guard seconds > 0 else { return 0 }
        return Double(delta(old, new)) / seconds
    }

    /// App memory (internal minus purgeable) plus wired plus compressed, the
    /// sum Activity Monitor shows as Memory Used.
    static func memoryUsed(_ pages: SystemReadings.MemoryPages) -> UInt64 {
        let app = pages.internalPages > pages.purgeablePages ? pages.internalPages - pages.purgeablePages : 0
        return (app + pages.wiredPages + pages.compressedPages) * pages.pageSize
    }

    private static func delta(_ old: UInt64, _ new: UInt64) -> UInt64 {
        new >= old ? new - old : 0
    }
}

/// Short labels for sizes and speeds. Disks and network use decimal units,
/// as Finder does ("512 GB", "850 KB/s"); memory uses binary ones, as Activity
/// Monitor does, so a 24 GB Mac reads "24 GB" and not "25.8 GB".
enum MonitorText {
    static func bytes(_ value: UInt64) -> String {
        scaled(Double(value), step: 1000, units: ["B", "KB", "MB", "GB", "TB"])
    }

    static func memory(_ value: UInt64) -> String {
        scaled(Double(value), step: 1024, units: ["B", "KB", "MB", "GB", "TB"])
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        scaled(bytesPerSecond, step: 1000, units: ["B/s", "KB/s", "MB/s", "GB/s"])
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    static func temperature(_ celsius: Double) -> String {
        "\(Int(celsius.rounded()))°C"
    }

    /// One decimal below 10 ("2.4 GB"), none above ("512 GB"), and no ".0".
    private static func scaled(_ value: Double, step: Double, units: [String]) -> String {
        var amount = max(value, 0)
        var index = 0
        while amount >= step, index < units.count - 1 {
            amount /= step
            index += 1
        }
        if index == 0 || amount >= 10 {
            return "\(Int(amount.rounded())) \(units[index])"
        }
        let text = String(format: "%.1f", amount)
        return "\(text.hasSuffix(".0") ? String(text.dropLast(2)) : text) \(units[index])"
    }
}
