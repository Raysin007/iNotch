import SwiftUI

/// The one place for shared visual values. Every view reads colours, type,
/// spacing, radii and motion from here instead of writing literals.
///
/// Swift note: an `enum` with no cases cannot be instantiated, which makes it a
/// tidy namespace for static values, like a frozen object in JavaScript.
enum NotchTheme {
    // MARK: Colours

    /// The notch itself. Always black so it blends with the physical cutout.
    static let surface = Color.black
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.6)
    static let textTertiary = Color.white.opacity(0.35)
    /// Cards and controls inside the notch sit on a faint white tint.
    static let fill = Color.white.opacity(0.08)
    static let fillHover = Color.white.opacity(0.14)
    static let fillPressed = Color.white.opacity(0.2)
    /// Progress tracks, the active part of a slider, selected states.
    static let accent = Color.white
    static let success = Color(red: 0.30, green: 0.85, blue: 0.45)
    static let failure = Color(red: 1.00, green: 0.42, blue: 0.40)
    static let warning = Color(red: 1.00, green: 0.78, blue: 0.30)
    static let shadow = Color.black.opacity(0.35)
    /// Highlight drawn while a file is dragged over the notch.
    static let dropHighlight = Color.white.opacity(0.22)

    // MARK: Spacing, on a base of 4 points

    enum Spacing {
        static let base: CGFloat = 4
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 12
        static let s4: CGFloat = 16
        static let s5: CGFloat = 20
        static let s6: CGFloat = 24
    }

    // MARK: Radii

    enum Radius {
        /// Outward curve where the shape meets the screen edge.
        static let earClosed: CGFloat = 6
        static let earOpen: CGFloat = 14
        /// Bottom corners of the shape.
        static let bottomClosed: CGFloat = 10
        static let bottomCompact: CGFloat = 14
        static let bottomAlert: CGFloat = 20
        static let bottomOpen: CGFloat = 26
        /// Cards and controls inside the open notch.
        static let card: CGFloat = 12
        static let control: CGFloat = 8
        static let thumbnail: CGFloat = 6
    }

    // MARK: Type

    enum Font {
        static let title = SwiftUI.Font.system(size: 15, weight: .semibold)
        static let body = SwiftUI.Font.system(size: 13, weight: .regular)
        static let bodyStrong = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let caption = SwiftUI.Font.system(size: 12, weight: .regular)
        static let label = SwiftUI.Font.system(size: 11, weight: .medium)
        /// Numbers that change often, so digits keep the same width.
        static let number = SwiftUI.Font.system(size: 12, weight: .medium, design: .rounded).monospacedDigit()
        static let iconLarge = SwiftUI.Font.system(size: 26, weight: .semibold)
        static let icon = SwiftUI.Font.system(size: 16, weight: .semibold)
        static let iconSmall = SwiftUI.Font.system(size: 13, weight: .semibold)
    }

    // MARK: Sizes

    enum Size {
        /// The expanded notch when the pointer hovers it.
        static let open = CGSize(width: 680, height: 290)
        /// Width added on each side of the notch in the compact (pill) state.
        static let wing: CGFloat = 104
        /// Extra height below the notch for a finished-activity announcement.
        static let alertExtraHeight: CGFloat = 60
        static let alertWidth: CGFloat = 440
        /// Small outward "ears" either side of the closed shape.
        static let ear: CGFloat = 8
        static let controlHeight: CGFloat = 28
        static let thumbnail: CGFloat = 44
        static let artwork: CGFloat = 64
        /// Width of the now playing card in the open notch.
        static let mediaCardWidth: CGFloat = 200
        /// Width of the month calendar card in the open notch.
        static let calendarWidth: CGFloat = 196
        /// Height of one day cell, the weekday row and the month header.
        static let dayCell: CGFloat = 16
        static let calendarWeekdayRow: CGFloat = 12
        static let calendarHeader: CGFloat = 20
        /// The small square buttons in the month header.
        static let smallControl: CGFloat = 20
        /// Artwork in the now playing card, and the round play button.
        static let artworkSmall: CGFloat = 56
        static let playButton: CGFloat = 32
        /// Height of the seek bar's hit area; the track itself is thinner.
        static let seekBar: CGFloat = 16
        /// How many activity rows the open notch lists before the rest is hidden.
        static let maxActivityRows = 3
        /// The home and terminal icons in the top left of the open notch.
        static let tabButton: CGFloat = 24
        /// Text size in the notch terminal. 11pt fits about 90 columns by 15 rows.
        static let terminalFontSize: CGFloat = 11
        /// The thumbnail or icon at the start of a clipboard row.
        static let clipboardPreview: CGFloat = 28
    }

    // MARK: Shadow under the shape when it is not closed

    enum Shadow {
        static let radius: CGFloat = 14
        static let yOffset: CGFloat = 8
    }

    // MARK: Motion

    /// One spring for state changes so shape and content move together.
    static let spring = Animation.spring(response: 0.38, dampingFraction: 0.78)
    /// For small things inside the notch: hover tints, progress, toggles.
    static let quick = Animation.spring(response: 0.25, dampingFraction: 0.85)
    /// One full turn per second, for indeterminate rings.
    static let spin = Animation.linear(duration: 1).repeatForever(autoreverses: false)
    /// Slow fade in and out for something that needs the user.
    static let pulse = Animation.easeInOut(duration: 0.9).repeatForever(autoreverses: true)

    // MARK: Timing

    enum Timing {
        /// How long a finished activity stays announced below the notch.
        static let alertSeconds: TimeInterval = 4
        /// How long the volume or brightness HUD stays after the last change.
        static let hudSeconds: TimeInterval = 1.5
        /// How long a finished activity stays in the list before it is removed.
        static let finishedActivitySeconds: TimeInterval = 60
        /// How often relative times like "in 12 min" are refreshed.
        static let calendarTickSeconds: UInt64 = 30
    }
}

/// Stand-in for `@State`. On this machine the project builds with Command Line
/// Tools, and the SDK's `@State` is a macro whose plugin ships only with Xcode,
/// so `@State` does not compile. Write `@StateObject private var hover = Local(false)`
/// and read or set `hover.value`. Behaves the same: SwiftUI keeps the object
/// alive for the view's lifetime and redraws when the value changes.
@MainActor
final class Local<Value>: ObservableObject {
    @Published var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

/// The one button style used inside the notch: a tinted capsule that brightens
/// on hover and press. Use `.buttonStyle(NotchButtonStyle())`.
struct NotchButtonStyle: ButtonStyle {
    var prominent = false
    @StateObject private var hover = Local(false)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NotchTheme.Font.label)
            .foregroundStyle(prominent ? NotchTheme.surface : NotchTheme.textPrimary)
            .padding(.horizontal, NotchTheme.Spacing.s3)
            .frame(height: NotchTheme.Size.controlHeight)
            .background(
                Capsule().fill(backgroundColor(pressed: configuration.isPressed))
            )
            .contentShape(Capsule())
            .onHover { hover.value = $0 }
            .animation(NotchTheme.quick, value: hover.value)
            .animation(NotchTheme.quick, value: configuration.isPressed)
    }

    private func backgroundColor(pressed: Bool) -> Color {
        if prominent {
            return pressed ? NotchTheme.textSecondary : NotchTheme.accent
        }
        if pressed { return NotchTheme.fillPressed }
        return hover.value ? NotchTheme.fillHover : NotchTheme.fill
    }
}

/// A round icon button, for small actions like remove, previous or next.
/// `prominent` fills the circle with the accent colour, for the one main
/// action in a group, like play. `size` and `font` shrink it for tight rows.
struct NotchIconButtonStyle: ButtonStyle {
    var prominent = false
    var size: CGFloat = NotchTheme.Size.controlHeight
    var font: SwiftUI.Font = NotchTheme.Font.icon
    @StateObject private var hover = Local(false)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .foregroundStyle(foreground(pressed: configuration.isPressed))
            .frame(width: size, height: size)
            .background(Circle().fill(background(pressed: configuration.isPressed)))
            .contentShape(Circle())
            .onHover { hover.value = $0 }
            .animation(NotchTheme.quick, value: hover.value)
            .animation(NotchTheme.quick, value: configuration.isPressed)
    }

    private func foreground(pressed: Bool) -> Color {
        if prominent { return NotchTheme.surface }
        return hover.value || pressed ? NotchTheme.textPrimary : NotchTheme.textSecondary
    }

    private func background(pressed: Bool) -> Color {
        if prominent { return pressed || hover.value ? NotchTheme.textSecondary : NotchTheme.accent }
        if pressed { return NotchTheme.fillPressed }
        return hover.value ? NotchTheme.fill : .clear
    }
}

/// Text that is also a button, like a heading that resets a view. Reads as
/// primary text and dims on hover to show it can be clicked.
struct NotchTextButtonStyle: ButtonStyle {
    @StateObject private var hover = Local(false)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(NotchTheme.Font.bodyStrong)
            .foregroundStyle(hover.value || configuration.isPressed ? NotchTheme.textSecondary : NotchTheme.textPrimary)
            .contentShape(Rectangle())
            .onHover { hover.value = $0 }
            .animation(NotchTheme.quick, value: hover.value)
    }
}

/// The shared progress bar. `fraction` nil draws an indeterminate shimmer.
struct NotchProgressBar: View {
    var fraction: Double?
    var tint: Color = NotchTheme.accent
    var height: CGFloat = 4

    @StateObject private var shimmer = Local<CGFloat>(0)

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(NotchTheme.fill)
                if let fraction {
                    Capsule()
                        .fill(tint)
                        .frame(width: max(height, proxy.size.width * CGFloat(min(max(fraction, 0), 1))))
                        .animation(NotchTheme.quick, value: fraction)
                } else {
                    Capsule()
                        .fill(tint.opacity(0.8))
                        .frame(width: proxy.size.width * 0.3)
                        .offset(x: shimmer.value * proxy.size.width * 0.7)
                        .onAppear {
                            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                                shimmer.value = 1
                            }
                        }
                }
            }
        }
        .frame(height: height)
    }
}

/// A rounded card inside the open notch.
struct NotchCard<Content: View>: View {
    var padding: CGFloat = NotchTheme.Spacing.s3
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: NotchTheme.Radius.card, style: .continuous)
                    .fill(NotchTheme.fill)
            )
    }
}

/// One line of secondary text used for empty states and failures inside a section.
struct NotchHint: View {
    var text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s2) {
            if let symbol {
                Image(systemName: symbol).font(NotchTheme.Font.iconSmall)
            }
            Text(text).font(NotchTheme.Font.caption)
        }
        .foregroundStyle(NotchTheme.textSecondary)
        .lineLimit(2)
        .multilineTextAlignment(.center)
    }
}
