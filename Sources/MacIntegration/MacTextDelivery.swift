import AppKit
import CoreGraphics
import DictationCore

/// Pastes text into the app that had focus when recording started, then puts the clipboard back.
/// It never pastes into a secure field, into a different place than the one recorded, or where
/// nothing can take text. In those cases it returns `.copyOnly` and the user copies from the UI.
@MainActor
public final class MacTextDelivery: TextDelivery {
    private var snapshots: [String: FocusSnapshot] = [:]
    private var counter = 0
    /// How long to wait before restoring the clipboard, so slow apps can read the paste first.
    public var restoreDelay: Duration = .milliseconds(400)

    private let currentFocus: @MainActor () -> FocusSnapshot?
    private let accessibilityGranted: @MainActor () -> Bool
    private let pasteboard: NSPasteboard
    private let sendPaste: @MainActor () -> Void

    /// The defaults use the real system. Tests pass fakes and a private pasteboard.
    public init(
        currentFocus: @escaping @MainActor () -> FocusSnapshot? = { FocusInspector.snapshot() },
        accessibilityGranted: @escaping @MainActor () -> Bool = { Permissions.accessibilityGranted },
        pasteboard: NSPasteboard = .general,
        sendPaste: @escaping @MainActor () -> Void = { MacTextDelivery.sendCommandV() }
    ) {
        self.currentFocus = currentFocus
        self.accessibilityGranted = accessibilityGranted
        self.pasteboard = pasteboard
        self.sendPaste = sendPaste
    }

    public func captureTarget() -> FocusTarget? {
        guard let snap = currentFocus() else { return nil }
        counter += 1
        let id = "target-\(counter)"
        snapshots = [id: snap] // keep only the latest
        return FocusTarget(id: id)
    }

    public func deliver(_ text: String, target: FocusTarget?) async -> DeliveryResult {
        guard accessibilityGranted() else { return .copyOnly(.noTextField) }
        guard let target, let original = snapshots[target.id], let now = currentFocus() else {
            return .copyOnly(.noTextField)
        }
        defer { snapshots = [:] }

        if original.kind == .secureField || now.kind == .secureField { return .copyOnly(.secureField) }
        if !FocusInspector.sameFocus(original, now) { return .copyOnly(.focusMoved) }
        if now.kind == .notTextField { return .copyOnly(.noTextField) }
        // `.unknown` means the app hides its focus. Paste: it is the same app and no secure input is active.

        await paste(text)
        return .pasted
    }

    // MARK: Paste with clipboard restore

    private struct SavedItem {
        var representations: [(type: NSPasteboard.PasteboardType, data: Data)]
    }

    private func paste(_ text: String) async {
        let pasteboard = self.pasteboard
        let saved: [SavedItem] = (pasteboard.pasteboardItems ?? []).map { item in
            SavedItem(representations: item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            })
        }

        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Ask clipboard managers not to record this temporary copy.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pasteboard.writeObjects([item])
        let ourChange = pasteboard.changeCount

        sendPaste()
        try? await Task.sleep(for: restoreDelay)

        // Only restore if nothing else touched the clipboard in the meantime.
        guard pasteboard.changeCount == ourChange else { return }
        pasteboard.clearContents()
        let restored: [NSPasteboardItem] = saved.map { saved in
            let item = NSPasteboardItem()
            for rep in saved.representations { item.setData(rep.data, forType: rep.type) }
            return item
        }
        if !restored.isEmpty { pasteboard.writeObjects(restored) }
    }

    public static func sendCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cgAnnotatedSessionEventTap)
        }
    }
}

/// Copies text to the clipboard (the fallback and the history menu).
@MainActor
public enum Clipboard {
    public static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
