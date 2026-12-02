import AppKit
import SwiftUI

/// The clipboard tab of the open notch: recent copies, newest first. Click a
/// row to copy it again; the notch says "Copied" on that row.
struct ClipboardPanel: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        NotchCard(padding: NotchTheme.Spacing.s2) {
            VStack(alignment: .leading, spacing: NotchTheme.Spacing.s2) {
                header
                if case .unavailable(let hint) = model.clipboardStatus {
                    VStack(spacing: NotchTheme.Spacing.s2) {
                        NotchHint(text: hint, symbol: "lock")
                            .multilineTextAlignment(.center)
                        Button("Open System Settings") { ClipboardStore.active?.requestAccess() }
                            .buttonStyle(NotchButtonStyle(prominent: true))
                    }
                    .frame(maxWidth: .infinity, maxHeight: model.clipboardItems.isEmpty ? .infinity : nil)
                }
                if model.clipboardItems.isEmpty {
                    if model.clipboardStatus == .active {
                        NotchHint(text: "Things you copy show up here", symbol: "doc.on.clipboard")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: NotchTheme.Spacing.s1) {
                            ForEach(model.clipboardItems) { item in
                                ClipboardRow(item: item)
                            }
                        }
                    }
                }
            }
        }
        .animation(NotchTheme.spring, value: model.clipboardItems)
    }

    private var header: some View {
        HStack {
            Text("Clipboard")
                .font(NotchTheme.Font.bodyStrong)
                .foregroundStyle(NotchTheme.textPrimary)
            Text("Kept until iNotch quits")
                .font(NotchTheme.Font.caption)
                .foregroundStyle(NotchTheme.textTertiary)
            Spacer(minLength: 0)
            if !model.clipboardItems.isEmpty {
                Button("Clear") { ClipboardStore.active?.clear() }
                    .buttonStyle(NotchButtonStyle())
                    .help("Forget everything in the clipboard history")
            }
        }
        .frame(height: NotchTheme.Size.smallControl)
    }
}

/// One copied thing: a preview, where it came from, and a remove button.
private struct ClipboardRow: View {
    let item: ClipboardItem
    @StateObject private var hover = Local(false)
    @StateObject private var justCopied = Local(false)

    var body: some View {
        HStack(spacing: NotchTheme.Spacing.s2) {
            preview
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(NotchTheme.Font.body)
                    .foregroundStyle(NotchTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(caption)
                    .font(NotchTheme.Font.caption)
                    .foregroundStyle(NotchTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: NotchTheme.Spacing.s2)
            if justCopied.value {
                Text("Copied")
                    .font(NotchTheme.Font.label)
                    .foregroundStyle(NotchTheme.success)
                    .transition(.opacity)
            } else if hover.value {
                Button {
                    ClipboardStore.active?.remove(item)
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(NotchIconButtonStyle(size: NotchTheme.Size.smallControl, font: NotchTheme.Font.iconSmall))
                .help("Remove from the history")
            }
        }
        .padding(.horizontal, NotchTheme.Spacing.s2)
        .padding(.vertical, NotchTheme.Spacing.s1)
        .background(
            RoundedRectangle(cornerRadius: NotchTheme.Radius.control, style: .continuous)
                .fill(hover.value ? NotchTheme.fillHover : NotchTheme.fill)
        )
        .contentShape(Rectangle())
        .onHover { hover.value = $0 }
        .onTapGesture { copy() }
        .help("Click to copy again")
        .animation(NotchTheme.quick, value: justCopied.value)
    }

    private func copy() {
        ClipboardStore.active?.copy(item)
        justCopied.value = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            justCopied.value = false
        }
    }

    @ViewBuilder private var preview: some View {
        let size = NotchTheme.Size.clipboardPreview
        switch item.content {
        case .image(let data):
            if let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: NotchTheme.Radius.thumbnail, style: .continuous))
            } else {
                symbol("photo", size: size)
            }
        case .files(let urls):
            Image(nsImage: NSWorkspace.shared.icon(forFile: urls[0].path))
                .resizable()
                .frame(width: size, height: size)
        case .text:
            symbol("text.alignleft", size: size)
        }
    }

    private func symbol(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(NotchTheme.Font.iconSmall)
            .foregroundStyle(NotchTheme.textSecondary)
            .frame(width: size, height: size)
    }

    private var title: String {
        switch item.content {
        case .text(let text):
            // One line: the first line that has something on it.
            let line = text.split(whereSeparator: \.isNewline).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return line.map { $0.trimmingCharacters(in: .whitespaces) } ?? text
        case .image(let data):
            if let image = NSImage(data: data) {
                return "Image, \(Int(image.size.width)) x \(Int(image.size.height))"
            }
            return "Image"
        case .files(let urls):
            return urls.count == 1 ? urls[0].lastPathComponent : "\(urls[0].lastPathComponent) and \(urls.count - 1) more"
        }
    }

    private var caption: String {
        let time = item.copiedAt.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        if case .text(let text) = item.content, text.contains(where: \.isNewline) {
            let lines = text.split(whereSeparator: \.isNewline).count
            return [item.sourceApp, "\(lines) lines", time].compactMap { $0 }.joined(separator: " · ")
        }
        return [item.sourceApp, time].compactMap { $0 }.joined(separator: " · ")
    }
}
