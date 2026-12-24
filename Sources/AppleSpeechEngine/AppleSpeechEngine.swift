@preconcurrency import AVFoundation
import AudioCapture
import DictationCore
import Foundation
import Speech

/// On-device transcription with Apple's SpeechAnalyzer. Audio never leaves the Mac.
public final class AppleSpeechEngine: TranscriptionEngine {
    public enum Transcriber: String, Sendable, CaseIterable {
        /// Supports custom vocabulary. The default.
        case dictation
        /// Better on plain speech, ignores custom vocabulary.
        case speech
    }

    private struct Config {
        var locale: Locale
        var microphoneUID: String?
    }

    private let config: Box<Config>
    private let transcriber: Transcriber

    public init(locale: Locale = Locale(identifier: "en-US"), transcriber: Transcriber = .dictation) {
        config = Box(Config(locale: locale, microphoneUID: nil))
        self.transcriber = transcriber
    }

    /// Changes take effect from the next dictation. A new language may need a model download,
    /// which happens through the normal first-run flow.
    public func configure(locale: Locale, microphoneUID: String?) {
        config.value = Config(locale: locale, microphoneUID: microphoneUID)
    }

    /// Languages the dictation transcriber supports on this Mac.
    public static func supportedLocales() async -> [Locale] {
        await DictationTranscriber.supportedLocales
    }

    private func makeModule() async throws -> any SpeechModule {
        let locale = config.value.locale
        switch transcriber {
        case .dictation:
            guard let loc = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
                throw DictationError.modelUnavailable
            }
            return DictationTranscriber(locale: loc, preset: .progressiveLongDictation)
        case .speech:
            guard let loc = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
                throw DictationError.modelUnavailable
            }
            return SpeechTranscriber(locale: loc, preset: .progressiveTranscription)
        }
    }

    public var isReady: Bool {
        get async {
            guard let module = try? await makeModule() else { return false }
            return await AssetInventory.status(forModules: [module]) == .installed
        }
    }

    public func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {
        let module = try await makeModule()
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) else { return }
        let source = request.progress
        let poll = Task {
            while !Task.isCancelled {
                progress(source.fractionCompleted)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        defer { poll.cancel() }
        try await request.downloadAndInstall()
        progress(1)
    }

    public func startSession(vocabulary: [String]) async throws -> any TranscriptionSession {
        guard await MicrophoneAccess.request() else { throw DictationError.permissionMissing(.microphone) }
        let module = try await makeModule()
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw DictationError.modelUnavailable
        }
        return try await AppleSpeechSession.start(
            module: module, format: format, vocabulary: vocabulary, microphoneUID: config.value.microphoneUID)
    }
}

/// Microphone to analyzer to text. Capture starts before the analyzer is ready, so the first
/// words are kept: audio is buffered in the stream until the analyzer reads it.
final class AppleSpeechSession: TranscriptionSession, @unchecked Sendable {
    let updates: AsyncStream<TranscriptUpdate>
    private let updatesContinuation: AsyncStream<TranscriptUpdate>.Continuation
    private let capture = AudioCapture()
    private let analyzer: SpeechAnalyzer
    private var analyzeTask: Task<Void, Error>?
    private var resultsTask: Task<String, Error>?

    private init(module: any SpeechModule) {
        (updates, updatesContinuation) = AsyncStream.makeStream()
        analyzer = SpeechAnalyzer(modules: [module])
    }

    static func start(
        module: any SpeechModule, format: AVAudioFormat, vocabulary: [String], microphoneUID: String?
    ) async throws -> AppleSpeechSession {
        let session = AppleSpeechSession(module: module)
        do {
            let continuation = session.updatesContinuation
            let audio: AsyncStream<CapturedBuffer>
            do {
                audio = try session.capture.start(outputFormat: format, deviceUID: microphoneUID) { continuation.yield(.level($0)) }
            } catch AudioCaptureError.noInputDevice {
                throw DictationError.engine("No microphone is available.")
            }

            if !vocabulary.isEmpty {
                let context = AnalysisContext()
                context.contextualStrings[.general] = vocabulary
                try await session.analyzer.setContext(context)
            }
            try await session.analyzer.prepareToAnalyze(in: format, withProgressReadyHandler: nil)

            let input = AsyncStream<AnalyzerInput> { out in
                let pump = Task {
                    for await chunk in audio { out.yield(AnalyzerInput(buffer: chunk.buffer)) }
                    out.finish()
                }
                out.onTermination = { _ in pump.cancel() }
            }
            let analyzer = session.analyzer
            session.analyzeTask = Task { _ = try await analyzer.analyzeSequence(input) }
            session.resultsTask = session.collectResults(from: module)
            return session
        } catch {
            session.cancel()
            throw error
        }
    }

    private func collectResults(from module: any SpeechModule) -> Task<String, Error> {
        let continuation = updatesContinuation
        if let t = module as? DictationTranscriber {
            return Task { try await Self.collect(t.results, continuation) { String($0.text.characters) } }
        } else if let t = module as? SpeechTranscriber {
            return Task { try await Self.collect(t.results, continuation) { String($0.text.characters) } }
        }
        return Task { "" }
    }

    private static func collect<S: AsyncSequence>(
        _ results: S,
        _ continuation: AsyncStream<TranscriptUpdate>.Continuation,
        text: @escaping @Sendable (S.Element) -> String
    ) async throws -> String where S.Element: SpeechModuleResult & Sendable {
        var finals = ""
        for try await result in results {
            let t = text(result)
            if result.isFinal {
                finals += t
                continuation.yield(.text(confirmed: finals, unconfirmed: ""))
            } else {
                continuation.yield(.text(confirmed: finals, unconfirmed: t))
            }
        }
        return finals
    }

    func finish() async throws -> String {
        capture.stop() // ends the audio stream, so analysis runs to the end of what was spoken
        defer { updatesContinuation.finish() }
        try await analyzeTask?.value
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        return try await resultsTask?.value ?? ""
    }

    func cancel() {
        capture.stop()
        analyzeTask?.cancel()
        resultsTask?.cancel()
        updatesContinuation.finish()
        let analyzer = analyzer
        Task { await analyzer.cancelAndFinishNow() }
    }
}

private final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T
    init(_ value: T) { stored = value }
    var value: T {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }
}
