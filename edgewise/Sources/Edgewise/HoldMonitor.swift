import AppKit
import EdgeCore

/// Marks events Edgewise sends, so it does not react to its own key presses.
let ownEventTag: Int64 = 0x45444745

extension HoldKey {
    var keyCode: Int64 {
        switch self {
        case .rightOption: return 61
        case .rightCommand: return 54
        case .leftControl: return 59
        case .globe: return 63
        }
    }

    /// Device-specific bit, so left and right versions of a key stay separate.
    var mask: UInt64 {
        switch self {
        case .rightOption: return 0x40
        case .rightCommand: return 0x10
        case .leftControl: return 0x01
        case .globe: return CGEventFlags.maskSecondaryFn.rawValue
        }
    }

    var generalFlag: CGEventFlags {
        switch self {
        case .rightOption: return .maskAlternate
        case .rightCommand: return .maskCommand
        case .leftControl: return .maskControl
        case .globe: return .maskSecondaryFn
        }
    }

    var label: String {
        switch self {
        case .rightOption: return "Right Option ⌥"
        case .rightCommand: return "Right Command ⌘"
        case .leftControl: return "Left Control ⌃"
        case .globe: return "Globe / fn"
        }
    }
}

/// Watches the hold key. While it is held, the pointer is frozen and clicks and scrolls are swallowed.
@MainActor
final class HoldMonitor {
    var holdKey = HoldKey.rightOption
    var onPress: () -> Void = {}
    var onRelease: () -> Void = {}
    /// Another key was pressed, so this is an ordinary shortcut and not a hold.
    var onInterrupted: () -> Void = {}

    private var keyTap: CFMachPort?
    /// Only switched on during a hold, so normal typing and pointing never pass through Edgewise.
    private var inputTap: CFMachPort?
    private var anchor = CGPoint.zero
    private(set) var isCapturing = false
    private var isDown = false

    var isRunning: Bool { keyTap != nil }

    func start() -> Bool {
        guard keyTap == nil else { return true }
        guard let keys = makeTap(mask: 1 << CGEventType.flagsChanged.rawValue, enabled: true) else { return false }
        let inputTypes: [UInt32] = [
            1, 2, 3, 4, 5, 6, 7, 10, 22, 25, 26, 27, // mouse, key down, scroll
            18, 29, 30, 31, 32, 34, // rotate, gesture, magnify, swipe, smart zoom, pressure
        ]
        guard let input = makeTap(mask: inputTypes.reduce(0) { $0 | (1 << UInt64($1)) }, enabled: false) else {
            CFMachPortInvalidate(keys)
            return false
        }
        keyTap = keys
        inputTap = input
        return true
    }

    func stop() {
        endCapture()
        for tap in [keyTap, inputTap].compactMap({ $0 }) { CFMachPortInvalidate(tap) }
        keyTap = nil
        inputTap = nil
        isDown = false
    }

    func beginCapture() {
        guard !isCapturing, let inputTap else { return }
        isCapturing = true
        anchor = CGEvent(source: nil)?.location ?? .zero
        CGAssociateMouseAndMouseCursorPosition(0)
        CGEvent.tapEnable(tap: inputTap, enable: true)
    }

    func endCapture() {
        guard isCapturing else { return }
        isCapturing = false
        if let inputTap { CGEvent.tapEnable(tap: inputTap, enable: false) }
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Catches a release that macOS never reported, so the pointer cannot stay frozen.
    func checkStillHeld() {
        // Both must agree: sending a shortcut can briefly change one of them.
        guard isDown, !CGEventSource.flagsState(.hidSystemState).contains(holdKey.generalFlag),
              !CGEventSource.keyState(.hidSystemState, key: CGKeyCode(holdKey.keyCode)) else { return }
        isDown = false
        onRelease()
    }

    private func makeTap(mask: UInt64, enabled: Bool) -> CFMachPort? {
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: enabled)
        return tap
    }

    /// Returns true when the event should be swallowed.
    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: true) }
            if isCapturing, let inputTap { CGEvent.tapEnable(tap: inputTap, enable: true) }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == ownEventTag { return false }

        switch type {
        case .flagsChanged:
            guard event.getIntegerValueField(.keyboardEventKeycode) == holdKey.keyCode else {
                if isDown { onInterrupted() }
                return false
            }
            let down = event.flags.rawValue & holdKey.mask != 0
            guard down != isDown else { return false }
            isDown = down
            if down { onPress() } else { onRelease() }
            return false
        case .keyDown:
            if isCapturing { onInterrupted() }
            return false
        default:
            guard isCapturing else { return false }
            let p = event.location
            if abs(p.x - anchor.x) + abs(p.y - anchor.y) > 0.5 { CGWarpMouseCursorPosition(anchor) }
            return true
        }
    }
}

/// Taps are attached to the main run loop, so this always runs on the main thread.
private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, info: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let info else { return Unmanaged.passUnretained(event) }
    let swallow = MainActor.assumeIsolated {
        Unmanaged<HoldMonitor>.fromOpaque(info).takeUnretainedValue().handle(type, event)
    }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
