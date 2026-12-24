import Foundation
import Observation

public struct DictationSettings: Sendable, Equatable {
    public var vocabulary: [String] = []
    public var replacements: [Replacement] = []
    /// Presses shorter than this are treated as accidental.
    public var minimumPress: TimeInterval = 0.3
    /// A second press within this time after a short tap starts hands-free mode.
    public var doubleTapWindow: TimeInterval = 0.4
    public init() {}
}

public enum DictationOutcome: Sendable, Equatable {
    case delivered(String)
    case copyOnly(String, CopyOnlyReason)
    case nothingHeard
    case cancelled
    case failed(DictationError)
}

/// The dictation state machine: idle, preparing, recording, finalising, delivering.
///
/// The hotkey layer calls `keyDown`, `keyUp`, `escapePressed` and `chordDetected`.
/// Cancel and error return to idle from any state, except while delivering: a paste in
/// flight cannot be recalled, so cancel does nothing then.
@MainActor @Observable
public final class DictationController {
    public enum State: Sendable, Equatable {
        case idle, preparing, recording, finalising, delivering
    }

    public private(set) var state: State = .idle
    public private(set) var isHandsFree = false
    public private(set) var confirmedText = ""
    public private(set) var unconfirmedText = ""
    public private(set) var level: Float = 0
    /// 0 to 1 while a model downloads, otherwise nil.
    public private(set) var downloadProgress: Double?
    public private(set) var lastOutcome: DictationOutcome?

    public var settings = DictationSettings()
    /// Called whenever a run ends with an outcome (not for ignored short presses).
    @ObservationIgnored public var onOutcome: (@MainActor (DictationOutcome) -> Void)?
    /// Called after every state change and every download progress change. For an ending run, `onOutcome` runs first.
    @ObservationIgnored public var onStateChange: (@MainActor () -> Void)?
    public let history: TranscriptHistory

    @ObservationIgnored private let engine: any TranscriptionEngine
    @ObservationIgnored private let delivery: any TextDelivery
    @ObservationIgnored private let now: @Sendable () -> TimeInterval

    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pressStartedAt: TimeInterval = 0
    @ObservationIgnored private var lastShortTapAt: TimeInterval?
    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private var target: FocusTarget?
    @ObservationIgnored private var session: (any TranscriptionSession)?
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    public init(
        engine: any TranscriptionEngine,
        delivery: any TextDelivery,
        history: TranscriptHistory = TranscriptHistory(),
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.engine = engine
        self.delivery = delivery
        self.history = history
        self.now = now
    }

    // MARK: Input events

    public func keyDown() {
        switch state {
        case .idle:
            let t = now()
            let handsFree = lastShortTapAt.map { t - $0 <= settings.doubleTapWindow } ?? false
            lastShortTapAt = nil
            begin(handsFree: handsFree)
        case .recording where isHandsFree:
            startFinalising()
        case .preparing where isHandsFree:
            stopRequested = true
        default:
            break
        }
    }

    public func keyUp() {
        guard !isHandsFree else { return }
        switch state {
        case .preparing, .recording:
            let t = now()
            if t - pressStartedAt < settings.minimumPress {
                lastShortTapAt = t
                teardown(outcome: nil)
            } else if state == .recording {
                startFinalising()
            } else {
                stopRequested = true
            }
        default:
            break
        }
    }

    /// Menu bar start/stop: starts hands-free dictation, or stops it.
    public func toggleHandsFree() {
        switch state {
        case .idle:
            lastShortTapAt = nil
            begin(handsFree: true)
        case .preparing where isHandsFree:
            stopRequested = true
        case .recording where isHandsFree:
            startFinalising()
        default:
            break
        }
    }

    public func escapePressed() {
        cancel()
    }

    /// The hotkey was used together with another key, so it is a normal shortcut.
    public func chordDetected() {
        lastShortTapAt = nil
        cancel()
    }

    public func cancel() {
        guard state != .idle, state != .delivering else { return }
        teardown(outcome: .cancelled)
    }

    /// Waits until all work started by earlier events has finished. For tests and shutdown.
    public func settled() async {
        var last: Task<Void, Never>?
        while let task = runTask, task != last {
            last = task
            await task.value
        }
    }

    // MARK: Flow

    private func begin(handsFree: Bool) {
        generation += 1
        let gen = generation
        isHandsFree = handsFree
        stopRequested = false
        pressStartedAt = now()
        confirmedText = ""
        unconfirmedText = ""
        level = 0
        lastOutcome = nil
        target = delivery.captureTarget()
        transition(to: .preparing)
        runTask = Task { await self.start(gen) }
    }

    private func start(_ gen: Int) async {
        do {
            if !(await engine.isReady) {
                downloadProgress = 0
                onStateChange?()
                try await engine.prepare { [weak self] p in
                    Task { @MainActor in
                        guard let self, self.generation == gen else { return }
                        self.downloadProgress = p
                        self.onStateChange?()
                    }
                }
                guard gen == generation else { return }
                downloadProgress = nil
                onStateChange?()
            }
            let s = try await engine.startSession(vocabulary: settings.vocabulary)
            guard gen == generation else {
                s.cancel()
                return
            }
            session = s
            transition(to: .recording)
            updatesTask = Task { [weak self] in
                for await update in s.updates {
                    guard let self, self.generation == gen else { return }
                    self.apply(update)
                }
            }
            if stopRequested { startFinalising() }
        } catch {
            guard gen == generation else { return }
            finish(.failed(Self.map(error)))
        }
    }

    private func startFinalising() {
        guard state == .recording, let session else { return }
        let gen = generation
        transition(to: .finalising)
        runTask = Task { await self.finalise(gen, session) }
    }

    private func finalise(_ gen: Int, _ session: any TranscriptionSession) async {
        do {
            let raw = try await session.finish()
            guard gen == generation else { return }
            updatesTask?.cancel()
            let text = Replacements.apply(settings.replacements, to: raw)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                finish(.nothingHeard)
                return
            }
            confirmedText = text
            unconfirmedText = ""
            transition(to: .delivering)
            let result = await delivery.deliver(text, target: target)
            history.add(text)
            switch result {
            case .pasted: finish(.delivered(text))
            case .copyOnly(let reason): finish(.copyOnly(text, reason))
            }
        } catch {
            guard gen == generation else { return }
            finish(.failed(Self.map(error)))
        }
    }

    private func apply(_ update: TranscriptUpdate) {
        guard state == .preparing || state == .recording else { return }
        switch update {
        case .text(let confirmed, let unconfirmed):
            confirmedText = confirmed
            unconfirmedText = unconfirmed
        case .level(let value):
            level = value
        }
    }

    /// Invalidates in-flight work, stops the session and returns to idle.
    private func teardown(outcome: DictationOutcome?) {
        generation += 1
        runTask?.cancel()
        updatesTask?.cancel()
        session?.cancel()
        finish(outcome)
    }

    private func finish(_ outcome: DictationOutcome?) {
        session = nil
        updatesTask?.cancel()
        state = .idle
        isHandsFree = false
        level = 0
        downloadProgress = nil
        stopRequested = false
        lastOutcome = outcome
        if let outcome { onOutcome?(outcome) }
        onStateChange?()
    }

    private func transition(to newState: State) {
        state = newState
        onStateChange?()
    }

    private static func map(_ error: Error) -> DictationError {
        (error as? DictationError) ?? .engine(error.localizedDescription)
    }
}
