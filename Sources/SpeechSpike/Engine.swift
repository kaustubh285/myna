@preconcurrency import AVFoundation
import Speech

enum EngineKind: String, CaseIterable {
    case dictation  // DictationTranscriber
    case speech     // SpeechTranscriber
}

struct Outcome {
    var text = ""
    var firstResult: Double?   // seconds from first audio to first result
    var stopToFinal: Double?   // seconds from end of audio to final text
    var total = 0.0
}

final class Marks: @unchecked Sendable {
    let start = Date()
    var firstResult: Date?
    var stop: Date?
}

typealias PartialHandler = @Sendable (_ finals: String, _ volatile: String) -> Void

private func collect<S: AsyncSequence>(
    _ results: S, marks: Marks, onPartial: PartialHandler?,
    text: @escaping @Sendable (S.Element) -> String
) async throws -> String where S.Element: SpeechModuleResult & Sendable {
    var finals = ""
    for try await r in results {
        if marks.firstResult == nil { marks.firstResult = Date() }
        let t = text(r)
        if r.isFinal {
            finals += t
            onPartial?(finals, "")
        } else {
            onPartial?(finals, t)
        }
    }
    return finals
}

func tidy(_ s: String) -> String {
    s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// Runs one transcription. `makeInput` receives the analyzer's preferred format and returns audio.
func analyze(
    kind: EngineKind, locale: Locale, vocabulary: [String], quiet: Bool = false,
    onPartial: PartialHandler? = nil,
    marks: Marks = Marks(),
    makeInput: (AVAudioFormat) async throws -> AsyncStream<AnalyzerInput>
) async throws -> Outcome {
    let module: any SpeechModule
    let transcriber: Task<String, Error>
    let analyzerBox: Unchecked<SpeechAnalyzer>

    func log(_ s: String) { if !quiet { FileHandle.standardError.write(Data((s + "\n").utf8)) } }

    switch kind {
    case .dictation:
        guard let loc = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
            throw SpikeError("Locale \(locale.identifier) unsupported by DictationTranscriber")
        }
        module = DictationTranscriber(locale: loc, preset: .progressiveLongDictation)
    case .speech:
        guard let loc = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw SpikeError("Locale \(locale.identifier) unsupported by SpeechTranscriber")
        }
        module = SpeechTranscriber(locale: loc, preset: .progressiveTranscription)
    }

    // Install the on-device model if needed.
    if await AssetInventory.status(forModules: [module]) != .installed,
       let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
        log("Downloading \(kind.rawValue) model...")
        let progress = request.progress
        let poll = Task {
            while !Task.isCancelled {
                log(String(format: "  %.0f%%", progress.fractionCompleted * 100))
                try? await Task.sleep(for: .seconds(1))
            }
        }
        defer { poll.cancel() }
        try await request.downloadAndInstall()
    }

    let analyzer = SpeechAnalyzer(modules: [module])
    analyzerBox = Unchecked(analyzer)

    if !vocabulary.isEmpty {
        let ctx = AnalysisContext()
        ctx.contextualStrings[.general] = vocabulary
        try await analyzer.setContext(ctx)
    }

    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
        throw SpikeError("No compatible audio format")
    }
    try await analyzer.prepareToAnalyze(in: format, withProgressReadyHandler: nil)

    switch kind {
    case .dictation:
        let t = module as! DictationTranscriber
        transcriber = Task { try await collect(t.results, marks: marks, onPartial: onPartial) { String($0.text.characters) } }
    case .speech:
        let t = module as! SpeechTranscriber
        transcriber = Task { try await collect(t.results, marks: marks, onPartial: onPartial) { String($0.text.characters) } }
    }

    let input = try await makeInput(format)
    let begin = Date()
    _ = try await analyzerBox.value.analyzeSequence(input)
    if marks.stop == nil { marks.stop = Date() }
    try await analyzerBox.value.finalizeAndFinishThroughEndOfInput()
    let text = try await transcriber.value
    let done = Date()

    return Outcome(
        text: tidy(text),
        firstResult: marks.firstResult.map { $0.timeIntervalSince(begin) },
        stopToFinal: marks.stop.map { done.timeIntervalSince($0) },
        total: done.timeIntervalSince(begin)
    )
}
