import Foundation

/// A live update from a transcription session.
public enum TranscriptUpdate: Sendable, Equatable {
    /// `confirmed` will not change. `unconfirmed` may still be revised (shown dimmed).
    case text(confirmed: String, unconfirmed: String)
    /// Input level from 0 to 1, for the level meter.
    case level(Float)
}

/// One recording and transcription run.
public protocol TranscriptionSession: Sendable {
    var updates: AsyncStream<TranscriptUpdate> { get }
    /// Stops capturing, waits for the final text and returns it.
    func finish() async throws -> String
    /// Stops immediately and discards everything.
    func cancel()
}

/// A speech engine. The Apple engine lives in `AppleSpeechEngine`; tests use a fake.
public protocol TranscriptionEngine: Sendable {
    /// False when a model still has to be downloaded.
    var isReady: Bool { get async }
    /// Installs what the engine needs. `progress` runs from 0 to 1.
    func prepare(progress: @escaping @Sendable (Double) -> Void) async throws
    /// Starts capturing audio and transcribing.
    func startSession(vocabulary: [String]) async throws -> any TranscriptionSession
}

public enum Permission: String, Sendable, Equatable, CaseIterable {
    case microphone
    case accessibility
    case speechRecognition
    case inputMonitoring
}

public enum DictationError: Error, Sendable, Equatable {
    case permissionMissing(Permission)
    case modelUnavailable
    case engine(String)
}
