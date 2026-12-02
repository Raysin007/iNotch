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
        case .running: return "arrow.triangle.2.circlepath"
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        }
    }

    /// "40%" for display, nil when progress is unknown.
    var percentText: String? {
        progress.map { "\(Int($0.rounded()))%" }
    }

    /// The word shown instead of a percent: running, done or failed.
    var stateWord: String {
        switch state {
        case .running: return "running"
        case .succeeded: return "done"
        case .failed: return "failed"
        }
    }

    /// Wall clock time from start to end, or to now while running.
    var elapsed: TimeInterval {
        (endedAt ?? Date()).timeIntervalSince(startedAt)
    }

    /// What the banner says under the title when the client gave no subtitle.
    var finishedText: String {
        state == .failed ? "Failed after \(DurationText.short(elapsed))" : "Finished in \(DurationText.short(elapsed))"
    }

    var stateTint: Color {
        switch state {
        case .running: return NotchTheme.textPrimary
        case .succeeded: return NotchTheme.success
        case .failed: return NotchTheme.failure
        }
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
            if let fraction = activity.fraction {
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
                .foregroundStyle(NotchTheme.textPrimary)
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
                withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) {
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
                if let percent = activity.percentText {
                    Text(percent)
                        .font(NotchTheme.Font.number)
                        .foregroundStyle(NotchTheme.textSecondary)
                }
            }
            NotchProgressBar(fraction: activity.fraction, height: thinLine)
        }
        .padding(.horizontal, NotchTheme.Spacing.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(NotchTheme.quick, value: activity.progress)
    }
}

// MARK: - Alert banner

/// Banner below the notch announcing a finished activity.
struct ActivityAlertView: View {
    var activity: Activity

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s3) {
            Image(systemName: activity.state == .failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                .font(NotchTheme.Font.iconLarge)
                .foregroundStyle(activity.stateTint)

            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                Text(activity.title)
                    .font(NotchTheme.Font.title)
                    .foregroundStyle(NotchTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(activity.subtitle ?? activity.finishedText)
                    .font(NotchTheme.Font.caption)
                    .foregroundStyle(NotchTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: NotchTheme.Spacing.s2)

            Text(activity.source)
                .font(NotchTheme.Font.label)
                .foregroundStyle(NotchTheme.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(NotchTheme.spring, value: activity.id)
    }
}

// MARK: - Open notch

/// List of activities inside the open notch: up to three rows, a Clear button
/// once something has finished, and a hint when the list is empty.
struct ActivitiesPanel: View {
    @ObservedObject var model: NotchViewModel

    /// How many rows fit beside the calendar row without crowding.
    private static let visibleRows = 3

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            if model.activities.isEmpty {
                NotchHint(text: "No active activities", symbol: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                        ForEach(Array(model.activities.prefix(ActivitiesPanel.visibleRows))) { activity in
                            ActivityRow(activity: activity, remove: { remove(activity) })
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if model.activities.contains(where: \.isFinished) {
                            HStack {
                                Spacer(minLength: 0)
                                Button("Clear", action: clearFinished)
                                    .buttonStyle(NotchButtonStyle())
                            }
                        }
                    }
                }
            }
        }
        .frame(height: NotchTheme.Size.activityPanelHeight)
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

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s2) {
            Image(systemName: activity.resolvedSymbol)
                .font(NotchTheme.Font.iconSmall)
                .foregroundStyle(activity.stateTint)
                .frame(width: NotchTheme.Spacing.s5)

            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s1) {
                Text(activity.title)
                    .font(NotchTheme.Font.bodyStrong)
                    .foregroundStyle(NotchTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if activity.isRunning, activity.progress != nil {
                    NotchProgressBar(fraction: activity.fraction, height: thinLine)
                } else if let subtitle = activity.subtitle ?? (activity.isFinished ? activity.finishedText : nil) {
                    Text(subtitle)
                        .font(NotchTheme.Font.caption)
                        .foregroundStyle(NotchTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: NotchTheme.Spacing.s2)

            if activity.isRunning, let percent = activity.percentText {
                Text(percent)
                    .font(NotchTheme.Font.number)
                    .foregroundStyle(NotchTheme.textSecondary)
            } else {
                Text(activity.stateWord)
                    .font(NotchTheme.Font.label)
                    .foregroundStyle(activity.isRunning ? NotchTheme.textSecondary : activity.stateTint)
            }

            Button(action: remove) {
                Image(systemName: "xmark")
            }
            .buttonStyle(NotchIconButtonStyle())
            .help("Remove")
        }
        .animation(NotchTheme.quick, value: activity.progress)
    }
}
