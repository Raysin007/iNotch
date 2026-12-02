import AudioToolbox
import CoreAudio
import Foundation

/// Reports changes to the output volume and mute state with CoreAudio
/// (research note 6).
///
/// It listens on the system object for the default output device changing, and
/// on that device for its main volume and mute. CoreAudio calls the listener
/// on a queue of our choosing, so the block does the read there and hops to
/// the main actor to report it.
@MainActor
final class VolumeMonitor {
    /// Called with level 0...1 and the mute state, only when something changed.
    var onChange: ((Double, Bool) -> Void)?

    private let queue = DispatchQueue(label: "com.notchapp.volume")
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var deviceListeners: [Listener] = []
    private var systemListener: Listener?
    private var last: Reading?

    struct Reading: Equatable {
        var level: Double
        var isMuted: Bool
    }

    /// A registered block plus the address it is registered for, so it can be
    /// removed again. CoreAudio needs the very same block object to remove it.
    private struct Listener {
        var object: AudioObjectID
        var address: AudioObjectPropertyAddress
        var block: AudioObjectPropertyListenerBlock
    }

    func start() {
        guard systemListener == nil else { return }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.defaultDeviceChanged()
            }
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        let status = AudioObjectAddPropertyListenerBlock(system, &address, queue, block)
        if status == noErr {
            systemListener = Listener(object: system, address: address, block: block)
        } else {
            NotchLog.error("hud", "Could not listen for default output device changes: \(status)")
        }

        attach(to: Self.defaultOutputDevice())
    }

    func stop() {
        detach()
        if var listener = systemListener {
            AudioObjectRemovePropertyListenerBlock(listener.object, &listener.address, queue, listener.block)
            systemListener = nil
        }
    }

    // MARK: Device subscription

    private func defaultDeviceChanged() {
        let newDevice = Self.defaultOutputDevice()
        guard newDevice != device else { return }
        NotchLog.debug("hud", "Default output device changed to \(newDevice)")
        detach()
        attach(to: newDevice)
    }

    private func attach(to newDevice: AudioObjectID) {
        device = newDevice
        guard newDevice != AudioObjectID(kAudioObjectUnknown) else {
            NotchLog.error("hud", "No default output device")
            return
        }

        // The first read sets the baseline quietly. The HUD only shows for changes.
        last = Self.read(newDevice)

        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var address = Self.address(selector, scope: kAudioObjectPropertyScopeOutput)
            guard AudioObjectHasProperty(newDevice, &address) else { continue }

            // Swift note: the block captures `newDevice` by value, so it keeps
            // reading the right device even after `self.device` moves on.
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                let reading = Self.read(newDevice)
                Task { @MainActor [weak self] in
                    self?.handle(reading)
                }
            }
            let status = AudioObjectAddPropertyListenerBlock(newDevice, &address, queue, block)
            if status == noErr {
                deviceListeners.append(Listener(object: newDevice, address: address, block: block))
            } else {
                NotchLog.error("hud", "Could not listen for volume property \(selector): \(status)")
            }
        }
    }

    private func detach() {
        for var listener in deviceListeners {
            AudioObjectRemovePropertyListenerBlock(listener.object, &listener.address, queue, listener.block)
        }
        deviceListeners.removeAll()
    }

    private func handle(_ reading: Reading?) {
        guard let reading, reading != last else { return }
        last = reading
        onChange?(reading.level, reading.isMuted)
    }

    // MARK: Reading, safe to call from any thread

    nonisolated private static func address(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    nonisolated private static func defaultOutputDevice() -> AudioObjectID {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr ? device : AudioObjectID(kAudioObjectUnknown)
    }

    nonisolated private static func read(_ device: AudioObjectID) -> Reading? {
        guard let level = readFloat(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) else { return nil }
        let muted = readUInt32(device, kAudioDevicePropertyMute).map { $0 != 0 } ?? false
        return Reading(level: Double(min(max(level, 0), 1)), isMuted: muted)
    }

    nonisolated private static func readFloat(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Float32? {
        var address = address(selector, scope: kAudioObjectPropertyScopeOutput)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }

    nonisolated private static func readUInt32(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
        var address = address(selector, scope: kAudioObjectPropertyScopeOutput)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return status == noErr ? value : nil
    }
}
