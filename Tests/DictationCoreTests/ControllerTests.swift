import Foundation
import Testing
@testable import DictationCore

@MainActor @Suite struct ControllerTests {
    // MARK: Hold to talk

    @Test func holdSpeakReleaseDeliversText() async {
        let h = Harness()
        h.engine.finalText = "hello world"
        h.controller.keyDown()
        #expect(h.controller.state == .preparing)
        await h.waitForRecording()
        #expect(h.controller.state == .recording)
        h.clock.advance(1.5)
        h.controller.keyUp()
        #expect(h.controller.state == .finalising)
        await h.controller.settled()

        #expect(h.controller.state == .idle)
        #expect(h.controller.lastOutcome == .delivered("hello world"))
        #expect(h.delivery.delivered.map(\.text) == ["hello world"])
        #expect(h.controller.history.entries.map(\.text) == ["hello world"])
    }

    @Test func targetIsCapturedWhenRecordingStarts() async {
        let h = Harness()
        h.delivery.targetAtStart = FocusTarget(id: "vscode")
        h.controller.keyDown()
        await h.waitForRecording()
        h.delivery.targetAtStart = FocusTarget(id: "safari") // focus moves while speaking
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.delivery.delivered.first?.target == FocusTarget(id: "vscode"))
    }

    @Test func livePartialsAndLevelReachTheController() async {
        let h = Harness()
        h.controller.keyDown()
        await h.waitForRecording()
        let session = h.engine.sessions.value[0]
        session.emit(.text(confirmed: "hello", unconfirmed: "wor"))
        session.emit(.level(0.4))
        for _ in 0..<100 where h.controller.level == 0 { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(h.controller.confirmedText == "hello")
        #expect(h.controller.unconfirmedText == "wor")
        #expect(h.controller.level == 0.4)
        h.controller.cancel()
    }

    @Test func vocabularyIsPassedToTheEngine() async {
        let h = Harness()
        h.controller.settings.vocabulary = ["Kubernetes", "Fastify"]
        h.controller.keyDown()
        await h.waitForRecording()
        #expect(h.engine.vocabularies.value == [["Kubernetes", "Fastify"]])
        h.controller.cancel()
    }

    @Test func replacementsAreAppliedBeforeDelivery() async {
        let h = Harness()
        h.engine.finalText = "I use type script"
        h.controller.settings.replacements = [Replacement(from: "type script", to: "TypeScript")]
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.delivery.delivered.map(\.text) == ["I use TypeScript"])
    }

    // MARK: Short presses and hands-free

    @Test func shortPressIsIgnored() async {
        let h = Harness()
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(0.2)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.state == .idle)
        #expect(h.controller.lastOutcome == nil)
        #expect(h.delivery.delivered.isEmpty)
        #expect(h.engine.sessions.value[0].cancelled.value)
    }

    @Test func shortPressBeforeEngineReadyIsIgnored() async {
        let h = Harness()
        h.engine.startDelay = .milliseconds(50)
        h.controller.keyDown()
        h.clock.advance(0.1)
        h.controller.keyUp()
        #expect(h.controller.state == .idle)
        await h.controller.settled()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(h.controller.state == .idle)
        #expect(h.engine.sessions.value.allSatisfy { $0.cancelled.value })
    }

    @Test func doubleTapStartsHandsFreeUntilTappedAgain() async {
        let h = Harness()
        h.controller.keyDown()
        h.clock.advance(0.1)
        h.controller.keyUp()
        h.clock.advance(0.2)
        h.controller.keyDown() // second press within the window
        #expect(h.controller.isHandsFree)
        await h.waitForRecording()
        h.clock.advance(5)
        h.controller.keyUp() // release does nothing in hands-free
        #expect(h.controller.state == .recording)
        h.clock.advance(2)
        h.controller.keyDown() // tap again to stop
        #expect(h.controller.state == .finalising)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .delivered("hello world"))
        #expect(!h.controller.isHandsFree)
    }

    @Test func slowSecondTapIsNotHandsFree() async {
        let h = Harness()
        h.controller.keyDown()
        h.clock.advance(0.1)
        h.controller.keyUp()
        h.clock.advance(1.0)
        h.controller.keyDown()
        #expect(!h.controller.isHandsFree)
        h.controller.cancel()
    }

    @Test func releaseDuringPreparingFinishesOnceReady() async {
        let h = Harness()
        h.engine.startDelay = .milliseconds(40)
        h.controller.keyDown()
        h.clock.advance(1) // held long enough
        h.controller.keyUp()
        #expect(h.controller.state == .preparing)
        await h.controller.settled()
        for _ in 0..<100 where h.controller.state != .idle { try? await Task.sleep(for: .milliseconds(5)) }
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .delivered("hello world"))
    }

    // MARK: Cancel

    @Test func escapeCancelsAndPastesNothing() async {
        let h = Harness()
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.escapePressed()
        #expect(h.controller.state == .idle)
        #expect(h.controller.lastOutcome == .cancelled)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.delivery.delivered.isEmpty)
        #expect(h.controller.history.entries.isEmpty)
        #expect(h.engine.sessions.value[0].cancelled.value)
    }

    @Test func hotkeyWithAnotherKeyCancels() async {
        let h = Harness()
        h.controller.keyDown()
        await h.waitForRecording()
        h.controller.chordDetected()
        #expect(h.controller.state == .idle)
        #expect(h.controller.lastOutcome == .cancelled)
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.delivery.delivered.isEmpty)
    }

    @Test func chordDoesNotArmHandsFree() async {
        let h = Harness()
        h.controller.keyDown()
        h.controller.chordDetected()
        h.clock.advance(0.1)
        h.controller.keyUp()
        h.controller.keyDown()
        #expect(!h.controller.isHandsFree)
        h.controller.cancel()
    }

    @Test func escapeWhileFinalisingCancels() async {
        let h = Harness()
        h.engine.finishDelay = .milliseconds(200)
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        #expect(h.controller.state == .finalising)
        h.controller.escapePressed()
        #expect(h.controller.state == .idle)
        await h.controller.settled()
        try? await Task.sleep(for: .milliseconds(250))
        #expect(h.delivery.delivered.isEmpty)
        #expect(h.controller.lastOutcome == .cancelled)
    }

    @Test func escapeWhenIdleDoesNothing() {
        let h = Harness()
        h.controller.escapePressed()
        #expect(h.controller.lastOutcome == nil)
        #expect(h.controller.state == .idle)
    }

    // MARK: Delivery fallbacks and empty results

    @Test(arguments: [CopyOnlyReason.focusMoved, .noTextField, .secureField])
    func copyOnlyFallbackIsReportedAndKeptInHistory(reason: CopyOnlyReason) async {
        let h = Harness()
        h.delivery.result = .copyOnly(reason)
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .copyOnly("hello world", reason))
        #expect(h.controller.state == .idle)
        #expect(h.controller.history.entries.map(\.text) == ["hello world"])
    }

    @Test func nothingHeardPastesNothing() async {
        let h = Harness()
        h.engine.finalText = "  \n "
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .nothingHeard)
        #expect(h.delivery.delivered.isEmpty)
        #expect(h.controller.history.entries.isEmpty)
    }

    @Test func textThatBecomesEmptyAfterReplacementsStillCountsAsHeard() async {
        let h = Harness()
        h.engine.finalText = "um"
        h.controller.settings.replacements = [Replacement(from: "um", to: "")]
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .nothingHeard)
    }

    // MARK: Errors

    @Test func missingPermissionReturnsToIdleWithReason() async {
        let h = Harness()
        h.engine.startError = DictationError.permissionMissing(.microphone)
        h.controller.keyDown()
        await h.controller.settled()
        #expect(h.controller.state == .idle)
        #expect(h.controller.lastOutcome == .failed(.permissionMissing(.microphone)))
        #expect(h.delivery.delivered.isEmpty)
    }

    @Test func unknownEngineErrorIsWrapped() async {
        struct Boom: LocalizedError { var errorDescription: String? { "boom" } }
        let h = Harness()
        h.engine.startError = Boom()
        h.controller.keyDown()
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .failed(.engine("boom")))
    }

    @Test func errorWhileFinalisingReturnsToIdle() async {
        let h = Harness()
        h.engine.finishError = DictationError.engine("lost audio")
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.state == .idle)
        #expect(h.controller.lastOutcome == .failed(.engine("lost audio")))
        #expect(h.delivery.delivered.isEmpty)
    }

    @Test func canDictateAgainAfterAnError() async {
        let h = Harness()
        h.engine.startError = DictationError.modelUnavailable
        h.controller.keyDown()
        await h.controller.settled()
        h.engine.startError = nil
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .delivered("hello world"))
    }

    // MARK: Model download

    @Test func firstRunDownloadsModelAndReportsProgress() async {
        let h = Harness()
        h.engine.ready = false
        h.controller.keyDown()
        for _ in 0..<200 where h.controller.downloadProgress == nil {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(h.controller.state == .preparing)
        #expect(h.controller.downloadProgress != nil)
        await h.waitForRecording()
        #expect(h.engine.prepareCalls.value == 1)
        #expect(h.controller.downloadProgress == nil)
        #expect(h.controller.state == .recording)
        h.controller.cancel()
    }

    @Test func readyEngineIsNotPrepared() async {
        let h = Harness()
        h.controller.keyDown()
        await h.waitForRecording()
        #expect(h.engine.prepareCalls.value == 0)
        h.controller.cancel()
    }

    // MARK: Busy states

    @Test func keyDownWhileBusyIsIgnored() async {
        let h = Harness()
        h.engine.finishDelay = .milliseconds(50)
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        #expect(h.controller.state == .finalising)
        h.controller.keyDown()
        #expect(h.controller.state == .finalising)
        await h.controller.settled()
        #expect(h.engine.sessions.value.count == 1)
    }

    @Test func stateOrderIsPreparingRecordingFinalisingDeliveringIdle() async {
        let h = Harness()
        var seen: [DictationController.State] = []
        func note() { if seen.last != h.controller.state { seen.append(h.controller.state) } }
        h.controller.keyDown(); note()
        await h.waitForRecording(); note()
        h.clock.advance(1)
        h.controller.keyUp(); note()
        for _ in 0..<200 where h.controller.state != .idle {
            note()
            try? await Task.sleep(for: .milliseconds(1))
        }
        note()
        #expect(seen.first == .preparing)
        #expect(seen.contains(.recording))
        #expect(seen.contains(.finalising))
        #expect(seen.last == .idle)
    }

    // MARK: Menu bar toggle and outcome callback

    @Test func menuToggleStartsAndStopsHandsFree() async {
        let h = Harness()
        h.controller.toggleHandsFree()
        #expect(h.controller.isHandsFree)
        await h.waitForRecording()
        h.clock.advance(3)
        h.controller.toggleHandsFree()
        #expect(h.controller.state == .finalising)
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .delivered("hello world"))
    }

    @Test func outcomeCallbackFiresOncePerRun() async {
        let h = Harness()
        var outcomes: [DictationOutcome] = []
        h.controller.onOutcome = { outcomes.append($0) }
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(outcomes == [.delivered("hello world")])

        // A short accidental press reports nothing.
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(0.1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(outcomes.count == 1)
    }

    // MARK: Hung engine

    @Test func hungEngineTimesOutInsteadOfStuckForever() async {
        let h = Harness()
        h.controller.settings.finaliseTimeout = .milliseconds(50)
        h.engine.finishDelay = .seconds(30)
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.state == .idle)
        #expect(h.controller.lastOutcome == .failed(.engine("Transcription timed out")))
        #expect(h.engine.sessions.value[0].cancelled.value)
        #expect(h.delivery.delivered.isEmpty)
    }

    @Test func normalFinishDoesNotTripTheTimeout() async {
        let h = Harness()
        h.controller.settings.finaliseTimeout = .milliseconds(500)
        h.engine.finishDelay = .milliseconds(20)
        h.controller.keyDown()
        await h.waitForRecording()
        h.clock.advance(1)
        h.controller.keyUp()
        await h.controller.settled()
        #expect(h.controller.lastOutcome == .delivered("hello world"))
        #expect(!h.engine.sessions.value[0].cancelled.value)
    }
}
