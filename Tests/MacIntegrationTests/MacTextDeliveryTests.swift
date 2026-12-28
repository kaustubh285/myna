import AppKit
import DictationCore
import Testing
@testable import MacIntegration

@MainActor @Suite struct MacTextDeliveryTests {
    /// A delivery wired to fakes: a private pasteboard, scripted focus, and a counter for Cmd+V.
    @MainActor final class Rig {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("myna-test-\(UUID().uuidString)"))
        var focus: FocusSnapshot? = FocusSnapshot(pid: 100, element: nil, kind: .textField)
        var accessibility = true
        var pasteCount = 0
        var duringPaste: (() -> Void)?
        var clipboardSeenByTarget: String?
        lazy var delivery: MacTextDelivery = {
            let d = MacTextDelivery(
                currentFocus: { [unowned self] in focus },
                accessibilityGranted: { [unowned self] in accessibility },
                pasteboard: pasteboard,
                sendPaste: { [unowned self] in
                    pasteCount += 1
                    clipboardSeenByTarget = pasteboard.string(forType: .string)
                    duringPaste?()
                })
            d.restoreDelay = .milliseconds(30)
            return d
        }()

        func deliver(_ text: String = "hello") async -> DeliveryResult {
            let target = delivery.captureTarget()
            return await delivery.deliver(text, target: target)
        }
    }

    // MARK: Where text may go

    @Test func pastesIntoATextField() async {
        let r = Rig()
        #expect(await r.deliver() == .pasted)
        #expect(r.pasteCount == 1)
        #expect(r.clipboardSeenByTarget == "hello")
    }

    @Test func passwordFieldNeverReceivesAPaste() async {
        let r = Rig()
        r.focus = FocusSnapshot(pid: 100, element: nil, kind: .secureField)
        r.pasteboard.clearContents()
        r.pasteboard.setString("my clipboard", forType: .string)
        #expect(await r.deliver() == .copyOnly(.secureField))
        #expect(r.pasteCount == 0)
        #expect(r.pasteboard.string(forType: .string) == "my clipboard") // untouched
    }

    @Test func focusMovingToAPasswordFieldMidDictationIsBlocked() async {
        let r = Rig()
        let target = r.delivery.captureTarget() // recording starts in a normal field
        r.focus = FocusSnapshot(pid: 100, element: nil, kind: .secureField)
        #expect(await r.delivery.deliver("secret?", target: target) == .copyOnly(.secureField))
        #expect(r.pasteCount == 0)
    }

    @Test func switchingAppsMeansNoPaste() async {
        let r = Rig()
        let target = r.delivery.captureTarget()
        r.focus = FocusSnapshot(pid: 200, element: nil, kind: .textField)
        #expect(await r.delivery.deliver("hi", target: target) == .copyOnly(.focusMoved))
        #expect(r.pasteCount == 0)
    }

    @Test func nonTextElementMeansNoPaste() async {
        let r = Rig()
        r.focus = FocusSnapshot(pid: 100, element: nil, kind: .notTextField)
        #expect(await r.deliver() == .copyOnly(.noTextField))
        #expect(r.pasteCount == 0)
    }

    @Test func appThatHidesItsFocusStillGetsThePaste() async {
        let r = Rig()
        r.focus = FocusSnapshot(pid: 100, element: nil, kind: .unknown)
        #expect(await r.deliver() == .pasted)
    }

    @Test func noFocusInformationMeansNoPaste() async {
        let r = Rig()
        r.focus = nil
        #expect(await r.deliver() == .copyOnly(.noTextField))
        #expect(r.pasteCount == 0)
    }

    @Test func withoutAccessibilityNothingIsPasted() async {
        let r = Rig()
        r.accessibility = false
        #expect(await r.deliver() == .copyOnly(.noTextField))
        #expect(r.pasteCount == 0)
    }

    // MARK: Clipboard is left as it was

    @Test func textClipboardIsRestored() async {
        let r = Rig()
        r.pasteboard.clearContents()
        r.pasteboard.setString("before", forType: .string)
        _ = await r.deliver("dictated")
        #expect(r.clipboardSeenByTarget == "dictated")
        #expect(r.pasteboard.string(forType: .string) == "before")
    }

    @Test func imageClipboardIsRestoredByteForByte() async throws {
        let r = Rig()
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.systemOrange.setFill()
            rect.fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setString("alt text", forType: .string)
        r.pasteboard.clearContents()
        r.pasteboard.writeObjects([item])

        _ = await r.deliver("dictated")

        let restored = try #require(r.pasteboard.pasteboardItems?.first)
        #expect(restored.data(forType: .png) == png)
        #expect(restored.string(forType: .string) == "alt text")
    }

    @Test func multipleClipboardItemsAreRestored() async {
        let r = Rig()
        let a = NSPasteboardItem(), b = NSPasteboardItem()
        a.setString("one", forType: .string)
        b.setString("two", forType: .string)
        r.pasteboard.clearContents()
        r.pasteboard.writeObjects([a, b])
        _ = await r.deliver("dictated")
        #expect(r.pasteboard.pasteboardItems?.compactMap { $0.string(forType: .string) } == ["one", "two"])
    }

    @Test func emptyClipboardIsLeftEmpty() async {
        let r = Rig()
        r.pasteboard.clearContents()
        _ = await r.deliver("dictated")
        #expect(r.pasteboard.string(forType: .string) == nil)
    }

    @Test func clipboardChangedByAnotherAppIsNotOverwritten() async {
        let r = Rig()
        r.pasteboard.clearContents()
        r.pasteboard.setString("before", forType: .string)
        // Another app writes to the clipboard after our paste and before the restore.
        // Done synchronously inside the paste, so the order is fixed and there is no race.
        r.duringPaste = { [pb = r.pasteboard] in
            pb.clearContents()
            pb.setString("copied meanwhile", forType: .string)
        }
        _ = await r.deliver("dictated")
        #expect(r.pasteboard.string(forType: .string) == "copied meanwhile")
    }

    @Test func transcriptIsMarkedSoClipboardManagersSkipIt() async {
        let r = Rig()
        r.duringPaste = { [pb = r.pasteboard] in
            let types = pb.pasteboardItems?.first?.types.map(\.rawValue) ?? []
            #expect(types.contains("org.nspasteboard.ConcealedType"))
            #expect(types.contains("org.nspasteboard.TransientType"))
        }
        _ = await r.deliver("dictated")
        #expect(r.pasteCount == 1)
    }
}
