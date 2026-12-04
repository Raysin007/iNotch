import AppKit
import NotchInstall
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
/// Refreshed each time the window opens and after every switch.
@MainActor
final class SettingsState: ObservableObject {
    @Published var shellInstalled = false
    @Published var claudeInstalled = false
    @Published var claudeSound = false
    @Published var gitStatus: GitHookInstaller.GlobalStatus = .notInstalled
    /// Whether pushes are followed into GitHub Actions, and whether gh exists.
    @Published var gitFollowsCI = false
    @Published var ghFound = false
    /// The last error per source ("shell", "claude", "git"), shown under its row.
    @Published var sourceErrors: [String: String] = [:]
    @Published var launchAtLogin = false
    @Published var cliPath: String?
    /// How the hooks spell the tool: `notch`, or a quoted path into the bundle.
    @Published var commandReference = "notch"

    /// Login items need a real app bundle, which `swift build` does not make.
    var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build"
    }

    /// The installers' view of the world, worked out fresh each time so a
    /// Homebrew install made while the window is open is picked up.
    private var environment: InstallEnvironment {
        InstallEnvironment.detect(executable: Self.bundledCLI)
    }

    func refresh() {
        let env = environment
        commandReference = env.command
        shellInstalled = ShellHookInstaller.isInstalled(env)
        let claude = ClaudeHookInstaller.status(env)
        claudeInstalled = claude.installed
        claudeSound = claude.sound
        gitStatus = GitHookInstaller.globalStatus(env)
        gitFollowsCI = GitHookInstaller.globalFollowsCI(env)
        ghFound = GitHubCLI.find() != nil
        launchAtLogin = isBundled && SMAppService.mainApp.status == .enabled
        cliPath = Self.findCLI()
    }

    // MARK: Sources

    func setShell(_ on: Bool) {
        perform("shell") { env in on ? try ShellHookInstaller.install(env) : try ShellHookInstaller.remove(env) }
    }

    func setClaude(_ on: Bool) {
        perform("claude") { env in
            on ? try ClaudeHookInstaller.install(env, sound: self.claudeSound) : try ClaudeHookInstaller.remove(env)
        }
    }

    /// Rewrites the Claude hooks with or without `--sound`.
    func setClaudeSound(_ on: Bool) {
        perform("claude") { env in try ClaudeHookInstaller.install(env, sound: on) }
    }

    func setGit(_ on: Bool) {
        perform("git") { env in on ? try GitHookInstaller.installGlobal(env, ci: self.gitFollowsCI) : try GitHookInstaller.removeGlobal(env) }
    }

    /// Rewrites the git hooks with or without `--ci`.
    func setGitCI(_ on: Bool) {
        perform("git") { env in try GitHookInstaller.installGlobal(env, ci: on) }
    }

    private func perform(_ key: String, _ work: (InstallEnvironment) throws -> InstallReport) {
        do {
            let report = try work(environment)
            sourceErrors[key] = nil
            NotchLog.debug("settings", "\(key): \(report.lines.first ?? "")")
        } catch {
            sourceErrors[key] = error.localizedDescription
            NotchLog.error("settings", "\(key): \(error.localizedDescription)")
        }
        refresh()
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

    /// The copy of the tool inside the app bundle, when running from one.
    static var bundledCLI: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/notch")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    /// The `notch` tool a terminal would find, else the copy inside the bundle.
    private static func findCLI() -> String? {
        let candidates = CommandLocator.usualFolders.map { "\($0)/notch" }
        if let found = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return found
        }
        return bundledCLI?.path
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
                SourceToggle(
                    title: "Terminal commands",
                    detail: "Any command that runs longer than 10 seconds, and how it ended. zsh only; takes effect in new terminal windows.",
                    isOn: Binding(get: { state.shellInstalled }, set: { state.setShell($0) }),
                    error: state.sourceErrors["shell"]
                )
                SourceToggle(
                    title: "git push",
                    detail: "Every push in every repository, and whether it went through. Each repository's own hooks still run.",
                    isOn: Binding(get: { state.gitStatus == .installed }, set: { state.setGit($0) }),
                    error: state.sourceErrors["git"],
                    disabledHint: gitDisabledHint
                )
                if state.gitStatus == .installed {
                    Toggle(isOn: Binding(get: { state.gitFollowsCI }, set: { state.setGitCI($0) })) {
                        Text("Follow GitHub Actions after the push")
                        Text(state.ghFound
                            ? "The push stays in the notch until its checks pass or fail, with a link to the run. Uses your gh sign in."
                            : "Needs the GitHub CLI: brew install gh, then gh auth login.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.leading, 20)
                }
                Text("Live activities are always on. They are what the notch command talks to.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Integrations") {
                SourceToggle(
                    title: "Claude Code",
                    detail: "Each session as one activity: working, needs you, finished. Adds hooks to ~/.claude/settings.json.",
                    isOn: Binding(get: { state.claudeInstalled }, set: { state.setClaude($0) }),
                    error: state.sourceErrors["claude"]
                )
                if state.claudeInstalled {
                    Toggle("Play a sound when Claude needs you", isOn: Binding(get: { state.claudeSound }, set: { state.setClaudeSound($0) }))
                        .padding(.leading, 20)
                }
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

                if !CommandLocator.isBareName(state.commandReference) {
                    Text("notch is not on your PATH, so Terminal commands, git push and Claude Code call the copy inside the app. If you move the app, switch them off and on again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                LabeledContent("Version", value: state.version)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, minHeight: 500)
    }

    /// Why the git switch is off limits, when another tool owns the hooks path.
    private var gitDisabledHint: String? {
        if case .otherHooksPath(let other) = state.gitStatus {
            return "git's global core.hooksPath is already set to \(other). Run notch install git inside a repository instead."
        }
        return nil
    }

    /// The permission or availability state for the features that have one.
    private func status(for feature: NotchSettings.Feature) -> FeatureStatus? {
        guard settings.isEnabled(feature) else { return nil }
        switch feature {
        case .nowPlaying: return model.mediaStatus
        case .calendar: return model.calendarStatus
        case .brightnessHUD: return model.brightnessStatus
        case .clipboard: return model.clipboardStatus
        case .downloads: return model.downloadsStatus
        case .volumeHUD, .shelf, .battery, .systemMonitor: return nil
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
                            Button("Open System Settings") {
                                // The clipboard has to ask once before macOS lists iNotch there.
                                if feature == .clipboard, let store = ClipboardStore.active {
                                    store.requestAccess()
                                } else {
                                    NSWorkspace.shared.open(pane)
                                }
                            }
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
        case .clipboard: return ClipboardStore.settingsURL
        case .downloads: return DownloadsWatcher.settingsURL
        default: return nil
        }
    }
}

/// A source switch: title, what it does, and any error from the last attempt.
private struct SourceToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var error: String?
    var disabledHint: String?

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                if let message = error ?? disabledHint {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(message).font(.caption).textSelection(.enabled)
                    }
                    .padding(.top, 2)
                }
            }
        }
        .disabled(disabledHint != nil)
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
