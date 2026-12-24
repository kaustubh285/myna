import CoreGraphics
import DictationCore
import Testing
@testable import MacIntegration

/// Drives the hotkey logic with synthetic keyboard events, so no hardware or permissions are needed.
@MainActor @Suite struct HotkeyMonitorTests {
    final class Log { var events: [String] = [] }

    private func monitor(_ key: ModifierHotkey, log: Log) -> HotkeyMonitor {
        let m = HotkeyMonitor()
        m.hotkey = key
        m.onKeyDown = { log.events.append("down") }
        m.onKeyUp = { log.events.append("up") }
        m.onChord = { log.events.append("chord") }
        m.onEscape = { log.events.append("esc") }
        return m
    }

    private func flagsChanged(_ keyCode: Int64, flags: UInt64) -> CGEvent {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        e.type = .flagsChanged
        e.setIntegerValueField(.keyboardEventKeycode, value: keyCode)
        e.flags = CGEventFlags(rawValue: flags)
        return e
    }

    private func keyDown(_ keyCode: Int64, flags: UInt64 = 0) -> CGEvent {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true)!
        e.flags = CGEventFlags(rawValue: flags)
        return e
    }

    // MARK: fn

    @Test func fnKeyMapping() {
        #expect(ModifierHotkey(.fn) == .fn)
        #expect(ModifierHotkey.fn.keyCode == 63)
    }

    @Test func fnPressAndReleaseAreDetected() {
        let log = Log()
        let m = monitor(.fn, log: log)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(63, flags: 0x800000))
        _ = m.handle(type: .flagsChanged, event: flagsChanged(63, flags: 0))
        #expect(log.events == ["down", "up"])
    }

    @Test func fnDoesNotRepeatWhileHeld() {
        let log = Log()
        let m = monitor(.fn, log: log)
        for _ in 0..<3 { _ = m.handle(type: .flagsChanged, event: flagsChanged(63, flags: 0x800000)) }
        #expect(log.events == ["down"])
    }

    @Test func fnWithAnotherKeyIsAShortcutNotDictation() {
        let log = Log()
        let m = monitor(.fn, log: log)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(63, flags: 0x800000))
        let swallowed = m.handle(type: .keyDown, event: keyDown(123, flags: 0x800000)) // fn + left arrow
        #expect(log.events == ["down", "chord"])
        #expect(!swallowed) // the shortcut still works
    }

    @Test func otherModifiersAreIgnoredWhenNotHeld() {
        let log = Log()
        let m = monitor(.fn, log: log)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(55, flags: 0x100000)) // Command alone
        _ = m.handle(type: .keyDown, event: keyDown(8, flags: 0x100000)) // Cmd+C
        #expect(log.events.isEmpty)
    }

    @Test func anotherModifierJoiningWhileHeldIsAChord() {
        let log = Log()
        let m = monitor(.fn, log: log)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(63, flags: 0x800000))
        _ = m.handle(type: .flagsChanged, event: flagsChanged(56, flags: 0x800000 | 0x20002)) // Shift joins
        #expect(log.events == ["down", "chord"])
    }

    @Test func mouseClickWhileHeldIsAChord() {
        let log = Log()
        let m = monitor(.fn, log: log)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(63, flags: 0x800000))
        let click = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!
        _ = m.handle(type: .leftMouseDown, event: click)
        #expect(log.events == ["down", "chord"])
    }

    // MARK: Right Option still works, and left and right are told apart

    @Test func rightOptionIgnoresLeftOption() {
        let log = Log()
        let m = monitor(.rightOption, log: log)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(58, flags: 0x80020)) // Left Option
        #expect(log.events.isEmpty)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(61, flags: 0x80040)) // Right Option
        #expect(log.events == ["down"])
    }

    @Test func releasingRightOptionWhileLeftIsStillHeldCountsAsRelease() {
        let log = Log()
        let m = monitor(.rightOption, log: log)
        _ = m.handle(type: .flagsChanged, event: flagsChanged(61, flags: 0x80040 | 0x20))
        _ = m.handle(type: .flagsChanged, event: flagsChanged(61, flags: 0x80020)) // left still down
        #expect(log.events == ["down", "up"])
    }

    // MARK: Esc

    @Test func escIsSwallowedOnlyWhileDictating() {
        let log = Log()
        let m = monitor(.fn, log: log)
        m.shouldConsumeEscape = { false }
        #expect(!m.handle(type: .keyDown, event: keyDown(53)))
        #expect(log.events.isEmpty)
        m.shouldConsumeEscape = { true }
        #expect(m.handle(type: .keyDown, event: keyDown(53)))
        #expect(log.events == ["esc"])
    }
}
