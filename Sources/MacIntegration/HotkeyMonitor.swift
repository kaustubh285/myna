import ApplicationServices
import CoreGraphics
import DictationCore
import Foundation

/// A modifier key used alone as a push-to-talk key.
public struct ModifierHotkey: Sendable, Equatable {
    public let keyCode: Int64
    /// Device-dependent flag bit that tells the left and right key apart.
    public let deviceMask: UInt64

    /// The fn / Globe key. Its state is the "secondary fn" modifier flag.
    public static let fn = ModifierHotkey(keyCode: 63, deviceMask: 0x800000)
    public static let rightOption = ModifierHotkey(keyCode: 61, deviceMask: 0x40)
    public static let rightCommand = ModifierHotkey(keyCode: 54, deviceMask: 0x10)
    public static let rightControl = ModifierHotkey(keyCode: 62, deviceMask: 0x2000)

    public init(keyCode: Int64, deviceMask: UInt64) {
        self.keyCode = keyCode
        self.deviceMask = deviceMask
    }

    public init(_ choice: HotkeyChoice) {
        switch choice {
        case .fn: self = .fn
        case .rightOption: self = .rightOption
        case .rightCommand: self = .rightCommand
        case .rightControl: self = .rightControl
        }
    }
}

/// Watches one modifier key with a CGEvent tap, because standard shortcut APIs do not handle a
/// lone Right Option. Needs Accessibility permission. Key events are never stored or logged.
@MainActor
public final class HotkeyMonitor {
    public var hotkey: ModifierHotkey = .fn
    public var onKeyDown: (() -> Void)?
    public var onKeyUp: (() -> Void)?
    /// The hotkey was used with another key, so it is part of a normal shortcut.
    public var onChord: (() -> Void)?
    public var onEscape: (() -> Void)?
    /// Return true while dictating. Esc is then swallowed and `onEscape` runs.
    public var shouldConsumeEscape: () -> Bool = { false }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var isDown = false

    public init() {}

    public var isRunning: Bool { tap != nil }

    /// Returns false if the tap could not be created (usually: Accessibility not granted yet).
    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
            // The tap runs on the main run loop, so this is already on the main thread.
            let swallow = MainActor.assumeIsolated { monitor.handle(type: type, event: event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        source = src
        return true
    }

    /// macOS can switch a tap off (sleep and wake, a slow callback). Turns it back on if so.
    public func ensureEnabled() {
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        isDown = false
    }

    /// Returns true if the event should be swallowed.
    func handle(type: CGEventType, event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            if isDown { // we may have missed the release
                isDown = false
                onKeyUp?()
            }
            return false

        case .flagsChanged:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == hotkey.keyCode {
                let down = event.flags.rawValue & hotkey.deviceMask != 0
                if down, !isDown {
                    isDown = true
                    onKeyDown?()
                } else if !down, isDown {
                    isDown = false
                    onKeyUp?()
                }
            } else if isDown {
                onChord?() // another modifier joined in
            }
            return false

        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if code == 53 { // Esc cancels while dictating, in hold and hands-free mode
                guard shouldConsumeEscape() else { return false }
                onEscape?()
                return true
            }
            if isDown { onChord?() }
            return false

        case .leftMouseDown, .rightMouseDown:
            if isDown { onChord?() } // for example Option-click
            return false

        default:
            return false
        }
    }
}
