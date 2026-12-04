import AppKit
import NotchProtocol
import SwiftUI

// The four activity views the core places into its slots: the two compact
// wings while something runs, the banner when it finishes, and the list in
// the open notch. Sizes come from the core; these only fill them.

// MARK: - Shared helpers

extension Activity {
    /// The SF Symbol to draw: the one the client asked for if it exists on
    /// this Mac, otherwise one picked from the state.
    var resolvedSymbol: String {
        if let icon, !icon.isEmpty, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil {
            return icon
        }
        switch state {
        case .running: return isTimer ? "timer" : "arrow.triangle.2.circlepath"
        case .waiting: return "hand.raised.fill"
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    /// "40%" for display, nil when progress is unknown. A timer shows the
    /// time left instead, like "24:59".
    var percentText: String? {
        if let remaining = remaining() { return DurationText.clock(remaining) }
        return progress.map { "\(Int($0.rounded()))%" }
    }

    /// The word shown instead of a percent: running, needs you, done or failed.
    var stateWord: String {
        switch state {
        case .running: return "Running"
        case .waiting: return "Needs you"
        case .succeeded: return "Done"
        case .failed: return "Failed"
        }
    }

    /// What the banner says under the title when the client gave no subtitle.
    var statusText: String {
        switch state {
        case .running: return isTimer ? "Timer" : "Running for \(DurationText.short(elapsed))"
        case .waiting: return "Waiting for you"
        case .succeeded: return "Finished in \(DurationText.short(elapsed))"
        case .failed: return "Failed after \(DurationText.short(elapsed))"
        }
    }

    /// A short hint for the link, shown as a tooltip.
    var linkHint: String? {
        guard let url else { return nil }
        if url.isFileURL, source == DownloadsWatcher.source { return "Show \(url.lastPathComponent) in Finder" }
        return url.isFileURL ? "Open \(url.lastPathComponent)" : "Open \(url.host ?? url.absoluteString)"
    }

    /// Wall clock time from start to end, or to now while running.
    var elapsed: TimeInterval {
        (endedAt ?? Date()).timeIntervalSince(startedAt)
    }

    var stateTint: Color {
        switch state {
        case .running: return NotchTheme.textPrimary
        case .waiting: return NotchTheme.warning
        case .succeeded: return NotchTheme.success
        case .failed: return NotchTheme.failure
        }
    }
}

/// Opens the activity's link through the store, so the click is logged in
/// the same place every other activity change is.
@MainActor
private func openLink(of activity: Activity) {
    guard activity.url != nil else { return }
    if let store = ActivityStore.current {
        store.open(activity)
    } else if let url = activity.url {
        NSWorkspace.shared.open(url)
    }
}

/// Fades in and out forever, for the "needs you" state. Swift note: a
/// `ViewModifier` is a reusable bundle of modifiers applied with `.modifier`.
private struct Pulse: ViewModifier {
    var active: Bool
    @StateObject private var dimmed = Local<Bool>(false)

    func body(content: Content) -> some View {
        content
            .opacity(active && dimmed.value ? 0.35 : 1)
            .onAppear { if active { start() } }
            .onChange(of: active) { _, isActive in
                if isActive { start() } else { dimmed.value = false }
            }
    }

    private func start() {
        withAnimation(NotchTheme.pulse) { dimmed.value = true }
    }
}

/// Strokes are half the spacing base, the thinnest line that still reads on a
/// Retina screen next to the real notch.
private let thinLine: CGFloat = NotchTheme.Spacing.base / 2

// MARK: - Compact wings

/// Left wing while an activity runs: its icon inside a progress ring. The ring
/// fills to the percent, or spins when the progress is unknown.
struct ActivityCompactLeading: View {
    var activity: Activity

    var body: some View {
        ZStack {
            Circle()
                .stroke(NotchTheme.fill, lineWidth: thinLine)
            if activity.isWaiting {
                Circle()
                    .stroke(NotchTheme.warning, lineWidth: thinLine)
                    .modifier(Pulse(active: true))
            } else if let fraction = activity.fraction {
                Circle()
                    .trim(from: 0, to: CGFloat(fraction))
                    .stroke(NotchTheme.accent, style: StrokeStyle(lineWidth: thinLine, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(NotchTheme.quick, value: fraction)
            } else {
                SpinningRing()
            }
            Image(systemName: activity.resolvedSymbol)
                .font(NotchTheme.Font.iconSmall)
                .foregroundStyle(activity.isWaiting ? NotchTheme.warning : NotchTheme.textPrimary)
                .modifier(Pulse(active: activity.isWaiting))
        }
        .frame(width: NotchTheme.Spacing.s6, height: NotchTheme.Spacing.s6)
        .padding(.leading, NotchTheme.Spacing.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// A short arc that turns forever, for activities with no known percent.
private struct SpinningRing: View {
    // Swift note: `Local` stands in for `@State` on this machine (see
    // NotchTheme.swift). SwiftUI keeps the object alive for the view's life
    // and redraws when `value` changes.
    @StateObject private var rotation = Local<Double>(0)

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(NotchTheme.accent, style: StrokeStyle(lineWidth: thinLine, lineCap: .round))
            .rotationEffect(.degrees(rotation.value))
            .onAppear {
                withAnimation(NotchTheme.spin) {
                    rotation.value = 360
                }
            }
    }
}

/// Right wing while an activity runs: title above a thin progress bar, with
/// the percent on the right when it is known.
struct ActivityCompactTrailing: View {
    var activity: Activity

    var body: some View {
        VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
            HStack(alignment: .firstTextBaseline, spacing: NotchTheme.Spacing.s2) {
                Text(activity.title)
                    .font(NotchTheme.Font.label)
                    .foregroundStyle(NotchTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if activity.isWaiting {
                    Text(activity.stateWord)
                        .font(NotchTheme.Font.label)
                        .foregroundStyle(NotchTheme.warning)
                } else if let percent = activity.percentText {
                    Text(percent)
                        .font(NotchTheme.Font.number)
                        .foregroundStyle(NotchTheme.textSecondary)
                }
            }
            if activity.isWaiting {
                Text(activity.subtitle ?? activity.statusText)
                    .font(NotchTheme.Font.caption)
                    .foregroundStyle(NotchTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                NotchProgressBar(fraction: activity.fraction)
            }
        }
        .padding(.horizontal, NotchTheme.Spacing.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(NotchTheme.quick, value: activity.progress)
    }
}

// MARK: - Alert banner

/// Banner below the notch announcing a finished activity, or one that needs
/// the user. Clicking it opens the activity's link when it has one.
struct ActivityAlertView: View {
    var activity: Activity

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s3) {
            Image(systemName: activity.resolvedSymbol)
                .font(NotchTheme.Font.iconLarge)
                .foregroundStyle(activity.stateTint)
                .modifier(Pulse(active: activity.isWaiting))

            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                Text(activity.title)
                    .font(NotchTheme.Font.title)
                    .foregroundStyle(NotchTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(activity.subtitle ?? activity.statusText)
                    .font(NotchTheme.Font.caption)
                    .foregroundStyle(NotchTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: NotchTheme.Spacing.s2)

            if activity.url != nil {
                Image(systemName: "arrow.up.right")
                    .font(NotchTheme.Font.iconSmall)
                    .foregroundStyle(NotchTheme.textSecondary)
            } else {
                Text(activity.source)
                    .font(NotchTheme.Font.label)
                    .foregroundStyle(NotchTheme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { openLink(of: activity) }
        .help(activity.linkHint ?? "")
        .animation(NotchTheme.spring, value: activity.id)
    }
}

// MARK: - Open notch

/// List of activities inside the open notch: up to three rows, a Clear button
/// once something has finished, and a hint when the list is empty.
struct ActivitiesPanel: View {
    @ObservedObject var model: NotchViewModel

    /// How many rows fit beside the calendar row without crowding.

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            if model.activities.isEmpty {
                NotchHint(text: "No active activities", symbol: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: NotchTheme.Spacing.s2) {
                        ForEach(Array(model.activities.prefix(NotchTheme.Size.maxActivityRows))) { activity in
                            ActivityRow(activity: activity, remove: { remove(activity) })
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if model.activities.contains(where: \.isFinished) {
                            HStack {
                                Spacer(minLength: 0)
                                Button("Clear", action: clearFinished)
                                    .buttonStyle(NotchButtonStyle())
                                    .help("Remove the finished activities")
                            }
                        }
                    }
                }
            }
        }
        .animation(NotchTheme.spring, value: model.activities)
    }

    private func remove(_ activity: Activity) {
        if let store = ActivityStore.current {
            store.apply(Request(command: .remove, id: activity.id))
        } else {
            model.activities.removeAll { $0.id == activity.id }
        }
    }

    /// Clears everything that is finished. Running activities stay, since the
    /// script behind them will keep sending updates.
    private func clearFinished() {
        let finished = model.activities.filter(\.isFinished)
        if let store = ActivityStore.current {
            for activity in finished {
                store.apply(Request(command: .remove, id: activity.id))
            }
        } else {
            model.activities.removeAll(where: \.isFinished)
        }
    }
}

/// One line of the list: icon, title and subtitle or bar, percent or state,
/// and a remove button.
private struct ActivityRow: View {
    var activity: Activity
    var remove: () -> Void

    /// (Local stands in for @State, see Theme/NotchTheme.swift.)
    @StateObject private var hover = Local(false)

    /// The middle column is narrow, so the row is two full width lines: the
    /// title with a short status at its end, then the subtitle or progress.
    /// The link and remove buttons take the status's place on hover instead
    /// of always squeezing the title.
    var body: some View {
        HStack(alignment: .top, spacing: NotchTheme.Spacing.s2) {
            Image(systemName: activity.resolvedSymbol)
                .font(NotchTheme.Font.iconSmall)
                .foregroundStyle(activity.stateTint)
                .modifier(Pulse(active: activity.isWaiting))
                .frame(width: NotchTheme.Spacing.s5, height: NotchTheme.Size.smallControl)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: NotchTheme.Spacing.s1) {
                    Text(activity.title)
                        .font(NotchTheme.Font.bodyStrong)
                        .foregroundStyle(NotchTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    trailing
                        // Swift note: fixedSize lets the status keep its own
                        // width, so "Running" never wraps onto two lines;
                        // the title is the part that gives way.
                        .fixedSize()
                }
                .frame(height: NotchTheme.Size.smallControl)

                if activity.state == .running, activity.progress != nil {
                    NotchProgressBar(fraction: activity.fraction)
                        .padding(.vertical, NotchTheme.Spacing.s1)
                } else if let subtitle = activity.subtitle ?? (activity.state == .running ? nil : activity.statusText) {
                    Text(subtitle)
                        .font(NotchTheme.Font.caption)
                        .foregroundStyle(NotchTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { openLink(of: activity) }
        .onHover { hover.value = $0 }
        .help(activity.linkHint ?? activity.title)
        .animation(NotchTheme.quick, value: activity.progress)
        .animation(NotchTheme.quick, value: hover.value)
    }

    @ViewBuilder private var trailing: some View {
        if hover.value {
            HStack(spacing: 2) {
                if activity.url != nil {
                    Button(action: { openLink(of: activity) }) {
                        Image(systemName: "arrow.up.right")
                    }
                    .buttonStyle(NotchIconButtonStyle(size: NotchTheme.Size.smallControl, font: NotchTheme.Font.label))
                    .help(activity.linkHint ?? "Open")
                }
                Button(action: remove) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(NotchIconButtonStyle(size: NotchTheme.Size.smallControl, font: NotchTheme.Font.label))
                .help("Remove")
            }
            .transition(.opacity)
        } else if activity.state == .running, let percent = activity.percentText {
            Text(percent)
                .font(NotchTheme.Font.number)
                .foregroundStyle(NotchTheme.textSecondary)
        } else {
            HStack(spacing: 2) {
                Text(activity.stateWord)
                    .font(NotchTheme.Font.label)
                    .foregroundStyle(activity.state == .running ? NotchTheme.textSecondary : activity.stateTint)
                if activity.url != nil {
                    // A hint that the row is a link; the button shows on hover.
                    Image(systemName: "arrow.up.right")
                        .font(NotchTheme.Font.label)
                        .foregroundStyle(NotchTheme.textTertiary)
                }
            }
            .lineLimit(1)
        }
    }
}
