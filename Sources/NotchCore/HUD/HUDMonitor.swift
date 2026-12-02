import Foundation

/// Watches system volume and display brightness and writes `hud` into the
/// model for a short time after each change.
///
/// macOS still draws its own volume and brightness bezel. Hiding it is not
/// possible without hacks, so this HUD appears next to it, not instead of it.
@MainActor
final class HUDMonitor {
    let model: NotchViewModel

    private let volume = VolumeMonitor()
    private let brightness = BrightnessMonitor()
    private let clearAfter: Duration
    private var clearTask: Task<Void, Never>?

    /// Swift note: a class initializer that hands off to another one must be
    /// marked `convenience`. The other one, the designated init, sets the fields.
    convenience init(model: NotchViewModel) {
        self.init(model: model, clearAfter: .seconds(NotchTheme.Timing.hudSeconds))
    }

    init(model: NotchViewModel, clearAfter: Duration) {
        self.model = model
        self.clearAfter = clearAfter
    }

    static let brightnessUnavailableHint = "Brightness cannot be read on this Mac or macOS version"

    /// Starts both indicators. The services normally use the two switches
    /// below instead, so each follows its own setting.
    func start() {
        setVolumeEnabled(true)
        setBrightnessEnabled(true)
    }

    func stop() {
        setVolumeEnabled(false)
        setBrightnessEnabled(false)
    }

    func setVolumeEnabled(_ isOn: Bool) {
        if isOn {
            volume.onChange = { [weak self] level, isMuted in
                self?.show(HUDState(kind: .volume, level: level, isMuted: isMuted))
            }
            volume.start()
        } else {
            volume.stop()
            volume.onChange = nil
            if model.hud?.kind == .volume { clear() }
        }
    }

    func setBrightnessEnabled(_ isOn: Bool) {
        if isOn {
            brightness.onChange = { [weak self] level in
                self?.show(HUDState(kind: .brightness, level: level))
            }
            let available = brightness.start()
            model.brightnessStatus = available ? .active : .unavailable(Self.brightnessUnavailableHint)
        } else {
            brightness.stop()
            brightness.onChange = nil
            model.brightnessStatus = .idle
            if model.hud?.kind == .brightness { clear() }
        }
    }

    private func clear() {
        clearTask?.cancel()
        clearTask = nil
        model.hud = nil
    }

    /// Shows the state now and schedules it to go away. Each new change
    /// restarts the timer, so the HUD stays up while the keys are held.
    func show(_ state: HUDState) {
        let percent = Int((state.level * 100).rounded())
        switch state.kind {
        case .volume:
            NotchLog.debug("hud", "Volume \(percent)%\(state.isMuted ? " muted" : "")")
        case .brightness:
            NotchLog.debug("hud", "Brightness \(percent)%")
        }

        model.hud = state

        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: self?.clearAfter ?? .zero)
            guard !Task.isCancelled else { return }
            self?.model.hud = nil
            self?.clearTask = nil
        }
    }
}
