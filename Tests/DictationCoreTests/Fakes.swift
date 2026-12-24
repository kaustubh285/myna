import Foundation
@testable import DictationCore

final class Box<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
}

final class FakeSession: TranscriptionSession, @unchecked Sendable {
    let updates: AsyncStream<TranscriptUpdate>
    private let continuation: AsyncStream<TranscriptUpdate>.Continuation
    let finalText: String
    let finishError: Error?
    let finishDelay: Duration
    let cancelled = Box(false)
    let finished = Box(false)

    init(finalText: String, finishError: Error? = nil, finishDelay: Duration = .zero) {
        (updates, continuation) = AsyncStream.makeStream()
        self.finalText = finalText
        self.finishError = finishError
        self.finishDelay = finishDelay
    }

    func emit(_ update: TranscriptUpdate) { continuation.yield(update) }

    func finish() async throws -> String {
        finished.value = true
        if finishDelay > .zero { try await Task.sleep(for: finishDelay) }
        continuation.finish()
        if let finishError { throw finishError }
        return finalText
    }

    func cancel() {
        cancelled.value = true
        continuation.finish()
    }
}

final class FakeEngine: TranscriptionEngine, @unchecked Sendable {
    var finalText = "hello world"
    var ready = true
    var startError: Error?
    var startDelay: Duration = .zero
    var finishError: Error?
    var finishDelay: Duration = .zero
    var downloadSteps: [Double] = [0.5, 1.0]

    let sessions = Box<[FakeSession]>([])
    let vocabularies = Box<[[String]]>([])
    let prepareCalls = Box(0)

    var isReady: Bool { get async { ready } }

    func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {
        prepareCalls.value += 1
        for step in downloadSteps { progress(step) }
        try await Task.sleep(for: .milliseconds(20))
    }

    func startSession(vocabulary: [String]) async throws -> any TranscriptionSession {
        vocabularies.value.append(vocabulary)
        if startDelay > .zero { try await Task.sleep(for: startDelay) }
        if let startError { throw startError }
        let session = FakeSession(finalText: finalText, finishError: finishError, finishDelay: finishDelay)
        sessions.value.append(session)
        return session
    }
}

@MainActor
final class FakeDelivery: TextDelivery {
    var result: DeliveryResult = .pasted
    var targetAtStart: FocusTarget? = FocusTarget(id: "notes")
    private(set) var delivered: [(text: String, target: FocusTarget?)] = []

    func captureTarget() -> FocusTarget? { targetAtStart }

    func deliver(_ text: String, target: FocusTarget?) async -> DeliveryResult {
        delivered.append((text, target))
        return result
    }
}

final class FakeClock: @unchecked Sendable {
    private let time = Box(100.0)
    var now: TimeInterval { time.value }
    func advance(_ seconds: TimeInterval) { time.value += seconds }
}

@MainActor
struct Harness {
    let engine = FakeEngine()
    let delivery = FakeDelivery()
    let clock = FakeClock()
    let controller: DictationController

    init(history: TranscriptHistory = TranscriptHistory()) {
        let clock = self.clock
        controller = DictationController(
            engine: engine, delivery: delivery, history: history, now: { clock.now }
        )
    }

    /// Lets the controller reach `.recording` after a key down.
    func waitForRecording() async {
        for _ in 0..<200 where controller.state != .recording {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}
