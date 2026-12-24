import Foundation
import Observation

/// What the floating pill should show, and when it goes away. No UI code, so it is unit tested.
@MainActor @Observable
public final class PillPresenter {
    public enum Phase: Sendable, Equatable {
        case hidden
        /// Downloading the speech model (progress 0 to 1), or just slow to start (nil).
        case preparing(progress: Double?)
        case listening(handsFree: Bool)
        case transcribing
        case delivered
        case notice(String)
        case copyOnly(text: String, reason: CopyOnlyReason)
        case failed(String)
    }

    public struct Timings: Sendable {
        public var tick: Duration = .milliseconds(1000)
        public var notice: Duration = .milliseconds(1500)
        public var failure: Duration = .seconds(4)
        public var copyOnly: Duration = .seconds(12)
        public var copied: Duration = .milliseconds(1000)
        /// Getting ready is hidden unless it takes longer than this, to avoid a flash.
        public var slowPrepare: Duration = .milliseconds(400)
        public init() {}
    }

    public private(set) var phase: Phase = .hidden

    @ObservationIgnored private let controller: DictationController
    @ObservationIgnored private let copy: @MainActor (String) -> Void
    @ObservationIgnored private let timings: Timings
    @ObservationIgnored private var shown: Phase?
    @ObservationIgnored private var slowPrepareReached = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var prepareTimer: Task<Void, Never>?
    @ObservationIgnored private var wasPreparing = false

    public init(
        controller: DictationController,
        timings: Timings = Timings(),
        copy: @escaping @MainActor (String) -> Void
    ) {
        self.controller = controller
        self.copy = copy
        self.timings = timings
    }

    /// Call from the controller's `onOutcome`.
    public func outcomeArrived(_ outcome: DictationOutcome) {
        switch outcome {
        case .delivered: show(.delivered, for: timings.tick)
        case .nothingHeard: show(.notice("Didn't catch that"), for: timings.notice)
        case .cancelled: show(nil, for: nil)
        case .failed(let error): show(.failed(Self.message(for: error)), for: timings.failure)
        case .copyOnly(let text, let reason): show(.copyOnly(text: text, reason: reason), for: timings.copyOnly)
        }
    }

    /// Call from the controller's `onStateChange`.
    public func stateChanged() {
        let preparing = controller.state == .preparing
        if preparing, !wasPreparing {
            slowPrepareReached = false
            prepareTimer?.cancel()
            prepareTimer = Task { [weak self, delay = timings.slowPrepare] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                self.slowPrepareReached = true
                self.refresh()
            }
        }
        if !preparing { prepareTimer?.cancel() }
        wasPreparing = preparing
        refresh()
    }

    /// The Copy button.
    public func copyTapped() {
        guard case .copyOnly(let text, _) = phase else { return }
        copy(text)
        show(.notice("Copied"), for: timings.copied)
    }

    public func dismiss() { show(nil, for: nil) }

    // MARK: Internals

    private func show(_ result: Phase?, for duration: Duration?) {
        timer?.cancel()
        shown = result
        refresh()
        guard result != nil, let duration else { return }
        timer = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self else { return }
            self.shown = nil
            self.refresh()
        }
    }

    private func refresh() {
        let next: Phase
        switch controller.state {
        case .idle:
            next = shown ?? .hidden
        case .preparing:
            clearResult()
            if let p = controller.downloadProgress { next = .preparing(progress: p) }
            else if slowPrepareReached { next = .preparing(progress: nil) }
            else { next = .hidden }
        case .recording:
            clearResult()
            next = .listening(handsFree: controller.isHandsFree)
        case .finalising, .delivering:
            clearResult()
            next = .transcribing
        }
        if next != phase { phase = next }
    }

    private func clearResult() {
        timer?.cancel()
        shown = nil
    }

    static func message(for error: DictationError) -> String {
        switch error {
        case .permissionMissing(let p):
            switch p {
            case .microphone: "Microphone permission is needed"
            case .accessibility: "Accessibility permission is needed"
            case .speechRecognition: "Speech Recognition permission is needed"
            case .inputMonitoring: "Input Monitoring permission is needed"
            }
        case .modelUnavailable: "The speech model is not available"
        case .engine: "Something went wrong. Try again."
        }
    }

    public static func copyOnlyExplanation(_ reason: CopyOnlyReason) -> String {
        switch reason {
        case .focusMoved: "Not pasted: you switched away"
        case .noTextField: "Not pasted: no text field"
        case .secureField: "Not pasted: secure field"
        }
    }

    /// The last part of a long transcript, cut at a word boundary, so the pill stays small.
    public static func tail(_ text: String, limit: Int = 150) -> String {
        guard text.count > limit else { return text }
        let cut = text.suffix(limit)
        if let space = cut.firstIndex(of: " ") { return "…" + cut[cut.index(after: space)...] }
        return "…" + cut
    }
}
