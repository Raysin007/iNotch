import AppKit
import ServiceManagement
import SwiftUI

/// Owns the one settings window. Created on first use, hidden on close, shown
/// again from the status bar menu.
///
/// Swift note: an accessory app (no Dock icon) can still show ordinary
/// windows. `NSApp.activate` brings it to the front even though the app is
/// never the active one otherwise.
@MainActor
final class SettingsWindowController {
    private let model: NotchViewModel
    private let settings: NotchSettings
    private let state = SettingsState()
    private var window: NSWindow?

    init(model: NotchViewModel, settings: NotchSettings) {
        self.model = model
        self.settings = settings
    }

    func show() {
        state.refresh()
        if window == nil {
            let view = SettingsView(model: model, settings: settings, state: state)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "iNotch Settings"
            window.contentView = NSHostingView(rootView: view)
            // Closing hides the window instead of freeing it, so it can be
            // shown again with its scroll position and size intact.
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Facts the window shows that live outside the app: which sources are
/// installed, where the command line tool is, whether login launch is on.
/// Refreshed each time the window opens.
@MainActor
final class SettingsState: ObservableObject {
    @Published var shellInstalled = false
    @Published var claudeInstalled = false
    @Published var launchAtLogin = false
    @Published var cliPath: String?

    /// Login items need a real app bundle, which `swift build` does not make.
    var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build"
    }

    func refresh() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let zshrc = (try? String(contentsOfFile: "\(home)/.zshrc", encoding: .utf8)) ?? ""
        shellInstalled = zshrc.contains("# iNotch")
        let claude = (try? String(contentsOfFile: "\(home)/.claude/settings.json", encoding: .utf8)) ?? ""
        claudeInstalled = claude.contains("notch hook claude")
        launchAtLogin = isBundled && SMAppService.mainApp.status == .enabled
        cliPath = Self.findCLI()
    }

    func setLaunchAtLogin(_ on: Bool) {
        guard isBundled else { return }
        do {
            // Swift note: `SMAppService.mainApp` registers the app itself as
            // a login item (macOS 13+). No helper or plist is needed.
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NotchLog.error("settings", "launch at login: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// The `notch` tool a terminal would find, else the copy inside the bundle.
    private static func findCLI() -> String? {
        let candidates = ["/opt/homebrew/bin/notch", "/usr/local/bin/notch"]
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/notch").path
        return FileManager.default.isExecutableFile(atPath: bundled) ? bundled : nil
    }
}

/// The window's content: feature switches with their permission status, the
/// built in sources, and general options. Uses the system form look rather
/// than the notch theme, because this is an ordinary macOS window.
struct SettingsView: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var settings: NotchSettings
    @ObservedObject var state: SettingsState

    var body: some View {
        Form {
            Section("Features") {
                ForEach(NotchSettings.Feature.allCases) { feature in
                    FeatureRow(feature: feature, isOn: settings.binding(for: feature), status: status(for: feature))
                }
                Text("Live activities are always on. They are what the notch command talks to.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Built in sources") {
                SourceRow(
                    title: "Terminal commands",
                    detail: "Shows any command that runs longer than 10 seconds. zsh only.",
                    installed: state.shellInstalled,
                    command: "notch install shell"
                )
                SourceRow(
                    title: "Claude Code",
                    detail: "Working, needs you, finished, one activity per session.",
                    installed: state.claudeInstalled,
                    command: "notch install claude"
                )
                SourceRow(
                    title: "git push",
                    detail: "Per repository. Run this inside the repository.",
                    installed: nil,
                    command: "notch install git"
                )
            }

            Section("General") {
                Toggle(isOn: Binding(get: { state.launchAtLogin }, set: { state.setLaunchAtLogin($0) })) {
                    Text("Open at login")
                    if !state.isBundled {
                        Text("Needs the app bundle from Scripts/bundle.sh.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(!state.isBundled)

                LabeledContent("Command line tool") {
                    if let path = state.cliPath {
                        HStack {
                            Text(path).font(.caption.monospaced()).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                            CopyButton(text: path.contains("/Contents/Helpers/") ? "ln -s \"\(path)\" /usr/local/bin/notch" : path)
                        }
                    } else {
                        Text("not found").foregroundStyle(.secondary)
                    }
                }
                if let path = state.cliPath, path.contains("/Contents/Helpers/") {
                    Text("Only the copy inside the app was found. Copy the link command above and run it in Terminal to put notch on your PATH.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Version", value: state.version)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 500)
    }

    /// The permission or availability state for the features that have one.
    private func status(for feature: NotchSettings.Feature) -> FeatureStatus? {
        guard settings.isEnabled(feature) else { return nil }
        switch feature {
        case .nowPlaying: return model.mediaStatus
        case .calendar: return model.calendarStatus
        case .brightnessHUD: return model.brightnessStatus
        case .volumeHUD, .shelf: return nil
        }
    }
}

private struct FeatureRow: View {
    let feature: NotchSettings.Feature
    @Binding var isOn: Bool
    let status: FeatureStatus?

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.title)
                Text(feature.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if case .unavailable(let hint) = status {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(hint).font(.caption)
                        if let pane = settingsPane {
                            Button("Open System Settings") { NSWorkspace.shared.open(pane) }
                                .controlSize(.small)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    /// The System Settings pane that grants what this feature needs.
    /// `x-apple.systempreferences:` links are how Apple's own apps deep link
    /// into System Settings.
    private var settingsPane: URL? {
        switch feature {
        case .nowPlaying: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
        case .calendar: return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        default: return nil
        }
    }
}

private struct SourceRow: View {
    let title: String
    let detail: String
    /// Nil when the app cannot tell, as with per repository git hooks.
    let installed: Bool?
    let command: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                    if let installed {
                        Text(installed ? "Installed" : "Not installed")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(installed ? Color.green.opacity(0.2) : Color.secondary.opacity(0.15), in: Capsule())
                    }
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(command).font(.caption.monospaced()).textSelection(.enabled)
            CopyButton(text: command)
        }
    }
}

/// Puts a line on the clipboard, for the commands the window cannot run itself.
private struct CopyButton: View {
    let text: String

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        } label: {
            Image(systemName: "doc.on.doc")
        }
        .buttonStyle(.borderless)
        .help("Copy")
    }
}
