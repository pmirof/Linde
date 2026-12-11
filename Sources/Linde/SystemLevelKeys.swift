import AppKit
import CoreGraphics
import IOKit.hidsystem

enum SystemLevelKey: Hashable {
    case volumeUp, volumeDown, mute, brightnessUp, brightnessDown

    init?(code: Int32) {
        switch code {
        case NX_KEYTYPE_SOUND_UP: self = .volumeUp
        case NX_KEYTYPE_SOUND_DOWN: self = .volumeDown
        case NX_KEYTYPE_MUTE: self = .mute
        case NX_KEYTYPE_BRIGHTNESS_UP: self = .brightnessUp
        case NX_KEYTYPE_BRIGHTNESS_DOWN: self = .brightnessDown
        default: return nil
        }
    }
}

final class SystemLevelKeys {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var consumedKeys: Set<SystemLevelKey> = []
    var adjust: ((SystemLevelKey, Float) -> Bool)?

    var isActive: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func start() {
        stop()
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<SystemLevelKeys>.fromOpaque(context).takeUnretainedValue()
            return monitor.consume(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let mask: CGEventMask = 1 << NSEvent.EventType.systemDefined.rawValue
        for location in [CGEventTapLocation.cghidEventTap, .cgSessionEventTap] {
            guard let port = CGEvent.tapCreate(
                tap: location, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: callback, userInfo: context
            ) else { continue }
            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
                CFMachPortInvalidate(port)
                continue
            }
            self.port = port
            self.source = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            return
        }
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
        source = nil
        port = nil
        consumedKeys.removeAll()
    }

    deinit { stop() }

    private func consume(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        guard type.rawValue == NSEvent.EventType.systemDefined.rawValue,
              let event = NSEvent(cgEvent: event), event.subtype.rawValue == NX_SUBTYPE_AUX_CONTROL_BUTTONS else { return false }
        return handle(data: event.data1, modifiers: event.modifierFlags)
    }

    func handle(data: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard let key = SystemLevelKey(code: Int32((data >> 16) & 0xFFFF)) else { return false }
        switch (data >> 8) & 0xFF {
        case 0x0B:
            return consumedKeys.remove(key) != nil
        case 0x0A:
            if key == .mute, (data & 1) != 0 { return consumedKeys.contains(key) }
            let modifiers = modifiers.intersection([.command, .control, .option, .shift])
            let fineStep = modifiers == [.option, .shift] && key != .mute
            guard modifiers.isEmpty || fineStep, adjust?(key, fineStep ? 1.0 / 64 : 1.0 / 16) == true else {
                consumedKeys.remove(key)
                return false
            }
            consumedKeys.insert(key)
            return true
        default:
            return false
        }
    }
}
