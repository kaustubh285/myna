@preconcurrency import AVFoundation
import Foundation
import Speech

let usage = """
SpeechSpike: Myna milestone 1

  record <out.wav> [--seconds N]
  file <in.wav> --engine dictation|speech [--vocab vocab.txt] [--realtime] [--max-seconds N]
  live --engine dictation|speech [--vocab vocab.txt] [--save out.wav] [--seconds N]
  compare <in.wav> --ref passage.txt --vocab vocab.txt

Options: --locale en-US (default)
"""

nonisolated(unsafe) var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func waitForStop(seconds: Double?) async {
    if let seconds {
        try? await Task.sleep(for: .seconds(seconds))
    } else {
        FileHandle.standardError.write(Data("Recording. Press Return to stop.\n".utf8))
        await Task.detached { _ = readLine() }.value
    }
}

func show(_ finals: String, _ volatile: String) {
    let line = tidy(finals + volatile)
    let shown = line.count > 110 ? "..." + line.suffix(107) : line
    print("\r\u{1B}[K\(shown)", terminator: "")
    fflush(stdout)
}

func run() async throws {
    guard let command = args.first else { print(usage); return }
    args.removeFirst()
    let locale = Locale(identifier: option("--locale") ?? "en-US")
    let seconds = option("--seconds").flatMap(Double.init)
    let vocab = try option("--vocab").map(readLines) ?? []
    let engineName = option("--engine")
    let save = option("--save")
    let refPath = option("--ref")
    let maxSeconds = option("--max-seconds").flatMap(Double.init)
    let realtime: Bool = {
        guard let i = args.firstIndex(of: "--realtime") else { return false }
        args.remove(at: i)
        return true
    }()

    func engine() throws -> EngineKind {
        guard let n = engineName, let k = EngineKind(rawValue: n) else { throw SpikeError("--engine dictation|speech required") }
        return k
    }

    switch command {
    case "record":
        guard let out = args.first else { throw SpikeError(usage) }
        try await requestMicAccess()
        let mic = MicCapture()
        _ = try mic.start(target: nil, wavURL: URL(fileURLWithPath: out))
        await waitForStop(seconds: seconds)
        mic.stop()
        print("Saved \(out)")

    case "file":
        guard let path = args.first else { throw SpikeError(usage) }
        let marks = Marks()
        let o = try await analyze(kind: engine(), locale: locale, vocabulary: vocab, marks: marks) {
            try fileInput(url: URL(fileURLWithPath: path), format: $0, realtime: realtime, maxSeconds: maxSeconds,
                          onEnd: { marks.stop = Date() })
        }
        print(o.text)
        if realtime {
            print(String(format: "\n[final text %.2fs after the audio ended; total run %.1fs]", o.stopToFinal ?? -1, o.total))
        } else {
            print(String(format: "\n[%.1fs to process]", o.total))
        }

    case "live":
        try await requestMicAccess()
        let kind = try engine()
        let mic = MicCapture()
        let marks = Marks()
        let o = try await analyze(kind: kind, locale: locale, vocabulary: vocab, onPartial: { show($0, $1) }, marks: marks) { format in
            let stream = try mic.start(target: format, wavURL: save.map { URL(fileURLWithPath: $0) })
            Task {
                await waitForStop(seconds: seconds)
                marks.stop = Date()
                mic.stop()
            }
            return stream
        }
        print("\r\u{1B}[K\(o.text)")
        print(String(format: "\n[first result %.2fs after start, final text %.2fs after stop]", o.firstResult ?? -1, o.stopToFinal ?? -1))

    case "compare":
        guard let path = args.first, let refPath else { throw SpikeError(usage) }
        let reference = try String(contentsOfFile: refPath, encoding: .utf8)
        let configs: [(String, EngineKind, [String])] = [
            ("dictation", .dictation, []),
            ("dictation + vocab", .dictation, vocab),
            ("speech", .speech, []),
            ("speech + vocab", .speech, vocab),
        ]
        var rows: [String] = []
        var transcripts: [String] = []
        for (name, kind, v) in configs {
            let o = try await analyze(kind: kind, locale: locale, vocabulary: v) {
                try fileInput(url: URL(fileURLWithPath: path), format: $0)
            }
            let (errs, n) = wordErrors(reference: reference, hypothesis: o.text)
            let (hit, missed) = termHits(terms: vocab, in: o.text)
            rows.append(String(format: "%-20@ WER %5.1f%% (%d/%d)   terms %d/%d   %.1fs",
                               name as NSString, 100 * Double(errs) / Double(n), errs, n, hit, vocab.count, o.total))
            transcripts.append("--- \(name)\nmissed: \(missed.joined(separator: ", "))\n\(o.text)\n")
        }
        print(rows.joined(separator: "\n"))
        print("\n" + transcripts.joined(separator: "\n"))

    default:
        print(usage)
    }
}

do { try await run() } catch { fail("Error: \(error)") }
