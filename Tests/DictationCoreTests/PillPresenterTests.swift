import Foundation
import Testing
@testable import DictationCore

@MainActor @Suite struct PillPresenterTests {
    final class Copied: @unchecked Sendable { var texts: [String] = [] }

    @MainActor struct Rig {
        let h = Harness()
        let presenter: PillPresenter
        let copied = Copied()

        init() {
            var timings = PillPresenter.Timings()
            timings.tick = .milliseconds(60)
            timings.notice = .milliseconds(60)
            timings.failure = .milliseconds(60)
            timings.copyOnly = .milliseconds(400)
            timings.copied = .milliseconds(60)
            timings.slowPrepare = .milliseconds(40)
            let copied = self.copied
            presenter = PillPresenter(controller: h.controller, timings: timings) { copied.texts.append($0) }
            let presenter = self.presenter
            h.controller.onOutcome = { presenter.outcomeArrived($0) }
            h.controller.onStateChange = { presenter.stateChanged() }
        }

        func waitFor(_ phase: PillPresenter.Phase) async {
            for _ in 0..<400 where presenter.phase != phase { try? await Task.sleep(for: .milliseconds(5)) }
        }

        func dictate(seconds: TimeInterval = 1) async {
            h.controller.keyDown()
            await h.waitForRecording()
            h.clock.advance(seconds)
            h.controller.keyUp()
            await h.controller.settled()
        }
    }

    @Test func hiddenWhenIdle() {
        let r = Rig()
        #expect(r.presenter.phase == .hidden)
    }

    @Test func listeningWhileRecording() async {
        let r = Rig()
        r.h.controller.keyDown()
        await r.h.waitForRecording()
        #expect(r.presenter.phase == .listening(handsFree: false))
        r.h.controller.cancel()
        #expect(r.presenter.phase == .hidden)
    }

    @Test func handsFreeIsReflected() async {
        let r = Rig()
        r.h.controller.toggleHandsFree()
        await r.h.waitForRecording()
        #expect(r.presenter.phase == .listening(handsFree: true))
        r.h.controller.cancel()
    }

    @Test func tickThenHidesAfterDelivery() async {
        let r = Rig()
        await r.dictate()
        #expect(r.presenter.phase == .delivered)
        await r.waitFor(.hidden)
        #expect(r.presenter.phase == .hidden)
    }

    @Test func transcribingWhileFinalising() async {
        let r = Rig()
        r.h.engine.finishDelay = .milliseconds(100)
        r.h.controller.keyDown()
        await r.h.waitForRecording()
        r.h.clock.advance(1)
        r.h.controller.keyUp()
        #expect(r.presenter.phase == .transcribing)
        await r.h.controller.settled()
    }

    @Test func nothingHeardShowsNotice() async {
        let r = Rig()
        r.h.engine.finalText = ""
        await r.dictate()
        #expect(r.presenter.phase == .notice("Didn't catch that"))
        await r.waitFor(.hidden)
        #expect(r.presenter.phase == .hidden)
    }

    @Test func cancelHidesImmediately() async {
        let r = Rig()
        r.h.controller.keyDown()
        await r.h.waitForRecording()
        r.h.controller.escapePressed()
        #expect(r.presenter.phase == .hidden)
    }

    @Test func shortPressNeverShowsAnything() async {
        let r = Rig()
        r.h.controller.keyDown()
        await r.h.waitForRecording()
        r.h.clock.advance(0.1)
        r.h.controller.keyUp()
        await r.h.controller.settled()
        #expect(r.presenter.phase == .hidden)
    }

    @Test func copyOnlyStaysUntilCopiedThenConfirms() async {
        let r = Rig()
        r.h.delivery.result = .copyOnly(.secureField)
        await r.dictate()
        #expect(r.presenter.phase == .copyOnly(text: "hello world", reason: .secureField))
        try? await Task.sleep(for: .milliseconds(150)) // still there: no short auto-hide
        #expect(r.presenter.phase == .copyOnly(text: "hello world", reason: .secureField))
        r.presenter.copyTapped()
        #expect(r.copied.texts == ["hello world"])
        #expect(r.presenter.phase == .notice("Copied"))
        await r.waitFor(.hidden)
        #expect(r.presenter.phase == .hidden)
    }

    @Test func copyOnlyEventuallyTimesOut() async {
        let r = Rig()
        r.h.delivery.result = .copyOnly(.focusMoved)
        await r.dictate()
        await r.waitFor(.hidden)
        #expect(r.presenter.phase == .hidden)
        #expect(r.copied.texts.isEmpty)
    }

    @Test func copyTappedOutsideCopyOnlyDoesNothing() async {
        let r = Rig()
        r.presenter.copyTapped()
        #expect(r.copied.texts.isEmpty)
    }

    @Test func newRunClearsPreviousResult() async {
        let r = Rig()
        r.h.delivery.result = .copyOnly(.noTextField)
        await r.dictate()
        r.h.controller.keyDown()
        await r.h.waitForRecording()
        #expect(r.presenter.phase == .listening(handsFree: false))
        r.h.controller.cancel()
    }

    @Test func failureShowsReadableMessage() async {
        let r = Rig()
        r.h.engine.startError = DictationError.permissionMissing(.microphone)
        r.h.controller.keyDown()
        await r.h.controller.settled()
        #expect(r.presenter.phase == .failed("Microphone permission is needed"))
        await r.waitFor(.hidden)
    }

    @Test func downloadShowsProgress() async {
        let r = Rig()
        r.h.engine.ready = false
        r.h.controller.keyDown()
        for _ in 0..<200 { if case .preparing = r.presenter.phase { break }; try? await Task.sleep(for: .milliseconds(1)) }
        guard case .preparing(let progress) = r.presenter.phase else {
            Issue.record("expected preparing, got \(r.presenter.phase)")
            return
        }
        #expect(progress != nil)
        await r.h.waitForRecording()
        r.h.controller.cancel()
    }

    @Test func quickStartDoesNotFlashGettingReady() async {
        let r = Rig()
        r.h.controller.keyDown()
        #expect(r.presenter.phase == .hidden) // preparing, but not slow yet
        await r.h.waitForRecording()
        r.h.controller.cancel()
    }

    @Test func slowStartShowsGettingReady() async {
        let r = Rig()
        r.h.engine.startDelay = .milliseconds(200)
        r.h.controller.keyDown()
        await r.waitFor(.preparing(progress: nil))
        #expect(r.presenter.phase == .preparing(progress: nil))
        await r.h.waitForRecording()
        r.h.controller.cancel()
    }

    @Test func tailKeepsShortTextAndCutsLongTextAtAWord() {
        #expect(PillPresenter.tail("short text") == "short text")
        let long = String(repeating: "word ", count: 100)
        let cut = PillPresenter.tail(long, limit: 50)
        #expect(cut.hasPrefix("…word"))
        #expect(cut.count <= 52)
    }
}
