import SwiftUI

/// "87%" and a battery icon, as in the menu bar: a bolt while charging, red
/// when low.
struct BatteryView: View {
    let battery: BatteryState

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s1) {
            Text("\(battery.percent)%")
                .font(NotchTheme.Font.number)
                .foregroundStyle(battery.isLow ? NotchTheme.failure : NotchTheme.textSecondary)
            Image(systemName: symbol)
                .font(NotchTheme.Font.iconSmall)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
        }
        .help(helpText)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(helpText)
    }

    var symbol: String {
        if battery.isCharging { return "battery.100percent.bolt" }
        switch battery.level {
        case ..<0.13: return "battery.0percent"
        case ..<0.38: return "battery.25percent"
        case ..<0.63: return "battery.50percent"
        case ..<0.88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private var tint: Color {
        if battery.isCharging { return NotchTheme.success }
        return battery.isLow ? NotchTheme.failure : NotchTheme.textPrimary
    }

    var helpText: String {
        var text = "Battery \(battery.percent)%"
        if battery.isCharging {
            text += ", charging"
        } else if battery.isOnPower {
            text += ", on power"
        }
        if let minutes = battery.minutesRemaining {
            let time = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
            text += battery.isCharging ? ", full in \(time)" : ", \(time) left"
        }
        return text
    }
}

/// The top right corner of the open notch: the clipboard tab and the battery.
struct NotchTrailingBar: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s2) {
            if model.isClipboardEnabled {
                Button {
                    withAnimation(NotchTheme.quick) {
                        model.openTab = model.openTab == .clipboard ? .home : .clipboard
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard.fill")
                }
                .buttonStyle(NotchTabButtonStyle(isSelected: model.openTab == .clipboard))
                .help("Clipboard history")
            }
            if let battery = model.battery {
                BatteryView(battery: battery)
            }
        }
    }
}
