import AudioToolbox
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import IOKit.ps

struct BatteryStatus: Equatable {
    let percent: Int
    let pluggedIn: Bool
    let charging: Bool

    var symbol: String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case 0...12: return "battery.0percent"
        case 13...37: return "battery.25percent"
        case 38...62: return "battery.50percent"
        case 63...87: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    static func read() -> Self? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(snapshot, source)?
                .takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = details[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return Self(
                percent: min(100, max(0, Int((100 * Double(current) / Double(maximum)).rounded()))),
                pluggedIn: details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                charging: details[kIOPSIsChargingKey] as? Bool ?? false
            )
        }
        return nil
    }
}

/// Moves to the neighboring multiple of `step`, like the system keys. The tolerance absorbs hardware rounding.
func steppedLevel(from level: Float, by step: Float) -> Float {
    let size = abs(step)
    let position = level / size
    let target = step > 0 ? (position + 0.05).rounded(.down) + 1 : (position - 0.05).rounded(.up) - 1
    return min(1, max(0, target * size))
}

struct SoundStatus: Equatable {
    enum Adjustment { case volume(Float), mute }

    let percent: Int
    let muted: Bool

    var symbol: String {
        if muted || percent == 0 { return "speaker.slash.fill" }
        if percent < 34 { return "speaker.wave.1.fill" }
        if percent < 67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    static func adjust(_ adjustment: Adjustment) -> Self? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var device = AudioDeviceID(kAudioObjectUnknown)
        guard read(system, address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal), into: &device),
              device != kAudioObjectUnknown else { return nil }

        let volumeControls = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar]
        let muteControl = address(kAudioDevicePropertyMute)
        var mute: UInt32 = 0
        let hasMute = read(device, muteControl, into: &mute)
        var volume: Float32 = 0
        let volumeControl = volumeControls.lazy.map { address($0) }.first { control in
            if case .volume = adjustment, mute == 0, !isSettable(device, control) { return false }
            return read(device, control, into: &volume) && volume.isFinite
        }
        guard let volumeControl else { return nil }

        switch adjustment {
        case .mute:
            guard hasMute else { return nil }
            mute = mute == 0 ? 1 : 0
            guard write(device, muteControl, value: mute) else { return nil }
        case .volume where mute != 0:
            guard write(device, muteControl, value: UInt32(0)) else { return nil }
            mute = 0
        case let .volume(step):
            let target = steppedLevel(from: volume, by: step)
            guard target == volume || write(device, volumeControl, value: target) else { return nil }
            volume = target
        }
        return Self(percent: Int((min(1, max(0, volume)) * 100).rounded()), muted: mute != 0)
    }

    private static func address(
        _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isSettable(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress) -> Bool {
        var address = property
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &address)
            && AudioObjectIsPropertySettable(object, &address, &settable) == noErr && settable.boolValue
    }

    private static func read<T>(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress, into value: inout T) -> Bool {
        var address = property
        guard AudioObjectHasProperty(object, &address) else { return false }
        return withUnsafeMutableBytes(of: &value) { buffer in
            var size = UInt32(buffer.count)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, buffer.baseAddress!) == noErr
        }
    }

    private static func write<T>(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress, value: T) -> Bool {
        guard isSettable(object, property) else { return false }
        var address = property
        return withUnsafeBytes(of: value) { buffer in
            AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(buffer.count), buffer.baseAddress!) == noErr
        }
    }
}

final class DisplayBrightness {
    private typealias Reader = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Writer = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private let library: UnsafeMutableRawPointer?
    private let reader: Reader?
    private let writer: Writer?

    init() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        let library = dlopen(path, RTLD_LAZY | RTLD_LOCAL)
        self.library = library
        reader = library.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
            .map { unsafeBitCast($0, to: Reader.self) }
        writer = library.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
            .map { unsafeBitCast($0, to: Writer.self) }
    }

    deinit {
        if let library { dlclose(library) }
    }

    func adjust(by step: Float, for display: CGDirectDisplayID) -> Int? {
        guard CGDisplayIsBuiltin(display) != 0, let reader, let writer else { return nil }
        var brightness: Float = 0
        guard reader(display, &brightness) == 0, brightness.isFinite else { return nil }
        let target = steppedLevel(from: brightness, by: step)
        guard target == brightness || writer(display, target) == 0 else { return nil }
        return Int((target * 100).rounded())
    }
}
