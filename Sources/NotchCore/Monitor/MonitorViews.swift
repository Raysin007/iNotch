import SwiftUI

/// The monitor tab of the open notch: CPU, memory and temperatures on top,
/// storage and network below. Samples once a second while it is on screen.
struct MonitorPanel: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        VStack(spacing: NotchTheme.Spacing.s2) {
            HStack(spacing: NotchTheme.Spacing.s2) {
                cpu
                memory
                temperature
            }
            HStack(spacing: NotchTheme.Spacing.s2) {
                storage
                network
            }
        }
        // Swift note: `.task` starts when the view appears and is cancelled
        // when it goes away, like a useEffect with a cleanup. So the Mac is
        // only sampled while this tab is on screen.
        .task {
            while !Task.isCancelled {
                SystemMonitor.active?.sample()
                try? await Task.sleep(nanoseconds: UInt64(SystemMonitor.interval * 1_000_000_000))
            }
        }
    }

    private var stats: SystemStats? { model.systemStats }

    private var cpu: some View {
        MonitorTile(title: "CPU", symbol: "cpu", value: stats?.cpuUsage.map(MonitorText.percent)) {
            Sparkline(values: stats?.cpuHistory ?? [], maximum: 1, tint: NotchTheme.accent)
        }
    }

    private var memory: some View {
        MonitorTile(title: "Memory", symbol: "memorychip", value: stats?.memoryFraction.map(MonitorText.percent)) {
            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                Spacer(minLength: 0)
                NotchProgressBar(fraction: stats?.memoryFraction ?? 0, tint: tint(for: stats?.memoryFraction))
                detail(stats?.memoryUsed.map { "\(MonitorText.memory($0)) of \(MonitorText.memory(stats?.memoryTotal ?? 0))" })
            }
        }
    }

    private var temperature: some View {
        MonitorTile(
            title: "Temperature",
            symbol: "thermometer.medium",
            value: stats?.cpuTemperature.map(MonitorText.temperature) ?? stats.map { thermalText($0.thermalState) },
            valueTint: temperatureTint
        ) {
            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                Spacer(minLength: 0)
                if stats?.cpuTemperature != nil {
                    detailRow("CPU", stats?.cpuTemperature)
                    detailRow("SSD", stats?.storageTemperature)
                    if stats?.batteryTemperature != nil {
                        detailRow("Battery", stats?.batteryTemperature)
                    }
                } else if let stats {
                    detail("Sensors unavailable, showing the thermal state (\(thermalText(stats.thermalState).lowercased()))")
                }
            }
        }
    }

    private var storage: some View {
        MonitorTile(title: "Storage", symbol: "internaldrive", value: stats?.storageFraction.map(MonitorText.percent)) {
            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                Spacer(minLength: 0)
                NotchProgressBar(fraction: stats?.storageFraction ?? 0, tint: tint(for: stats?.storageFraction))
                if let used = stats?.storageUsed, let total = stats?.storageTotal {
                    detail("\(MonitorText.bytes(used)) of \(MonitorText.bytes(total)), \(MonitorText.bytes(total - used)) free")
                } else {
                    detail(nil)
                }
            }
        }
    }

    private var network: some View {
        MonitorTile(title: "Network", symbol: "network", value: nil) {
            HStack(alignment: .bottom, spacing: NotchTheme.Spacing.s3) {
                VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                    speed("arrow.down", stats?.downloadSpeed)
                    speed("arrow.up", stats?.uploadSpeed)
                }
                .frame(width: 96, alignment: .leading)
                ZStack {
                    let peak = max((stats?.downloadHistory ?? []).max() ?? 0, (stats?.uploadHistory ?? []).max() ?? 0, 1)
                    Sparkline(values: stats?.downloadHistory ?? [], maximum: peak, tint: NotchTheme.accent)
                    Sparkline(values: stats?.uploadHistory ?? [], maximum: peak, tint: NotchTheme.textTertiary)
                }
            }
        }
    }

    private func speed(_ symbol: String, _ value: Double?) -> some View {
        HStack(spacing: NotchTheme.Spacing.s1) {
            Image(systemName: symbol)
                .font(NotchTheme.Font.label)
                .foregroundStyle(NotchTheme.textSecondary)
            Text(value.map(MonitorText.speed) ?? "–")
                .font(NotchTheme.Font.number)
                .foregroundStyle(NotchTheme.textPrimary)
                .lineLimit(1)
        }
    }

    private func detail(_ text: String?) -> some View {
        Text(text ?? " ")
            .font(NotchTheme.Font.caption)
            .foregroundStyle(NotchTheme.textSecondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func detailRow(_ label: String, _ celsius: Double?) -> some View {
        HStack {
            Text(label).foregroundStyle(NotchTheme.textSecondary)
            Spacer(minLength: 0)
            Text(celsius.map(MonitorText.temperature) ?? "–").foregroundStyle(NotchTheme.textPrimary)
        }
        .font(NotchTheme.Font.number)
    }

    /// Green while there is room, amber past 75 percent, red past 90.
    private func tint(for fraction: Double?) -> Color {
        guard let fraction else { return NotchTheme.accent }
        if fraction >= 0.9 { return NotchTheme.failure }
        if fraction >= 0.75 { return NotchTheme.warning }
        return NotchTheme.success
    }

    private var temperatureTint: Color {
        if let celsius = stats?.cpuTemperature {
            if celsius >= 95 { return NotchTheme.failure }
            if celsius >= 80 { return NotchTheme.warning }
            return NotchTheme.textPrimary
        }
        switch stats?.thermalState {
        case .serious?, .critical?: return NotchTheme.failure
        case .fair?: return NotchTheme.warning
        default: return NotchTheme.textPrimary
        }
    }

    private func thermalText(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}

/// A card with an icon, a title, a big value on the right, and anything
/// below. Every tile in a row gets the same width.
private struct MonitorTile<Content: View>: View {
    let title: String
    let symbol: String
    let value: String?
    var valueTint: Color = NotchTheme.textPrimary
    @ViewBuilder var content: Content

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s3) {
            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s2) {
                HStack(spacing: NotchTheme.Spacing.s2) {
                    Image(systemName: symbol)
                        .font(NotchTheme.Font.iconSmall)
                        .foregroundStyle(NotchTheme.textSecondary)
                    Text(title)
                        .font(NotchTheme.Font.label)
                        .foregroundStyle(NotchTheme.textSecondary)
                    Spacer(minLength: 0)
                    if let value {
                        Text(value)
                            .font(NotchTheme.Font.title.monospacedDigit())
                            .foregroundStyle(valueTint)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A small line graph of recent values, newest on the right, with a soft
/// fill under the line.
struct Sparkline: View {
    let values: [Double]
    let maximum: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            let points = Self.points(values: values, maximum: maximum, size: proxy.size, slots: SystemMonitor.historyLength)
            ZStack {
                if let first = points.first, let last = points.last {
                    Path { path in
                        path.move(to: CGPoint(x: first.x, y: proxy.size.height))
                        points.forEach { path.addLine(to: $0) }
                        path.addLine(to: CGPoint(x: last.x, y: proxy.size.height))
                        path.closeSubpath()
                    }
                    .fill(tint.opacity(0.15))
                    Path { path in
                        path.addLines(points)
                    }
                    .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .animation(nil, value: values)
    }

    /// Lays the values out right aligned, so the graph fills in from the
    /// right as samples arrive.
    static func points(values: [Double], maximum: Double, size: CGSize, slots: Int) -> [CGPoint] {
        guard values.count > 1, maximum > 0, slots > 1 else { return [] }
        let step = size.width / CGFloat(slots - 1)
        let start = CGFloat(slots - values.count) * step
        return values.enumerated().map { index, value in
            let fraction = min(max(value / maximum, 0), 1)
            return CGPoint(x: start + CGFloat(index) * step, y: size.height * (1 - CGFloat(fraction)))
        }
    }
}
