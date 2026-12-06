import Carbon
import CoreGraphics
import Foundation
import IOKit.hid

struct WorkKeyFrame {
    var held = Set<CGKeyCode>()
    var taps = Set<CGKeyCode>()
    var newPresses = 0

    mutating func record(_ key: CGKeyCode, down: Bool, repeated: Bool = false) {
        if down {
            let inserted = held.insert(key).inserted
            if inserted || repeated { taps.insert(key) }
            if inserted && !repeated { newPresses += 1 }
        } else {
            held.remove(key)
        }
    }
}

// The listeners run on the main run loop, and exist only while work mode is selected.
final class WorkKeyboard {
    private let visualKeys: Set<CGKeyCode>
    private var state = WorkKeyFrame()
    private var hid: IOHIDManager?
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?

    var isListening: Bool { hid != nil || tapSource != nil }

    init(keys: Set<CGKeyCode>) { visualKeys = keys }

    func start() {
        guard !isListening, CGPreflightListenEventAccess() else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let devices = [kHIDUsage_GD_Keyboard, kHIDUsage_GD_Keypad].map { usage in
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: usage]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, devices as CFArray)
        IOHIDManagerRegisterInputValueCallback(manager, { context, result, _, value in
            guard result == kIOReturnSuccess, let context else { return }
            Unmanaged<WorkKeyboard>.fromOpaque(context).takeUnretainedValue().receiveHID(value)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        if IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
            hid = manager
        } else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        }

        let events: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                eventsOfInterest: mask, callback: { _, type, event, context in
            if let context { Unmanaged<WorkKeyboard>.fromOpaque(context).takeUnretainedValue().receiveEvent(type, event) }
            return Unmanaged.passUnretained(event)
        }, userInfo: context)
        if let tap, let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) {
            tapSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        } else if let tap {
            CFMachPortInvalidate(tap)
            self.tap = nil
        }
    }

    func stop() {
        if let hid {
            IOHIDManagerUnscheduleFromRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(hid, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        hid = nil
        tap = nil
        tapSource = nil
        state = WorkKeyFrame()
    }

    func frame(secure: Bool) -> WorkKeyFrame {
        if secure { state = WorkKeyFrame() }
        let result = state
        state.taps.removeAll()
        state.newPresses = 0
        return result
    }

    private func receiveHID(_ value: IOHIDValue) {
        guard !IsSecureEventInputEnabled() else { state = WorkKeyFrame(); return }
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == kHIDPage_KeyboardOrKeypad,
              let key = Self.key(forUsage: IOHIDElementGetUsage(element)), visualKeys.contains(key) else { return }
        state.record(key, down: IOHIDValueGetIntegerValue(value) != 0)
    }

    private func receiveEvent(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            state = WorkKeyFrame()
            if let tap, CGPreflightListenEventAccess() { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard !IsSecureEventInputEnabled() else { state = WorkKeyFrame(); return }
        let key = CGKeyCode(clamping: event.getIntegerValueField(.keyboardEventKeycode))
        guard visualKeys.contains(key) else { return }
        let down = type == .keyDown || (type == .flagsChanged && CGEventSource.keyState(.combinedSessionState, key: key))
        state.record(key, down: down, repeated: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
    }

    static func key(forUsage usage: UInt32) -> CGKeyCode? {
        let letters: [CGKeyCode] = [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]
        let digits: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
        let functions: [CGKeyCode] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        let modifiers: [CGKeyCode] = [59, 56, 58, 55, 62, 60, 61, 54]
        switch usage {
        case 0x04...0x1D: return letters[Int(usage - 0x04)]
        case 0x1E...0x27: return digits[Int(usage - 0x1E)]
        case 0x3A...0x45: return functions[Int(usage - 0x3A)]
        case 0xE0...0xE7: return modifiers[Int(usage - 0xE0)]
        default:
            return [0x28: 36, 0x29: 53, 0x2A: 51, 0x2B: 48, 0x2C: 49, 0x2D: 27, 0x2E: 24,
                    0x2F: 33, 0x30: 30, 0x31: 42, 0x33: 41, 0x34: 39, 0x35: 50, 0x36: 43, 0x37: 47,
                    0x38: 44, 0x39: 57, 0x4F: 124, 0x50: 123, 0x51: 125, 0x52: 126][usage]
        }
    }
}
