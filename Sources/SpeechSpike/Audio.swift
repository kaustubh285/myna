@preconcurrency import AVFoundation
import Speech

/// Converts buffers to the analyzer's preferred format.
final class BufferConverter: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let outFormat: AVAudioFormat

    init?(from: AVAudioFormat, to: AVAudioFormat) {
        guard let c = AVAudioConverter(from: from, to: to) else { return nil }
        converter = c
        outFormat = to
    }

    func convert(_ input: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let ratio = outFormat.sampleRate / input.format.sampleRate
        let capacity = AVAudioFrameCount((Double(input.frameLength) * ratio).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, outStatus in
            if supplied {
                outStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return input
        }
        return status == .error ? nil : out
    }
}

/// Feeds an audio file to the analyzer. With `realtime` it is paced like a live microphone, and
/// `onEnd` runs at the moment the last audio has been delivered (the "key release").
func fileInput(
    url: URL, format: AVAudioFormat, realtime: Bool = false, maxSeconds: Double? = nil,
    onEnd: (@Sendable () -> Void)? = nil
) throws -> AsyncStream<AnalyzerInput> {
    let file = try AVAudioFile(forReading: url)
    guard let converter = BufferConverter(from: file.processingFormat, to: format) else {
        throw SpikeError("Cannot convert \(file.processingFormat) to \(format)")
    }
    let box = Unchecked((file, converter))
    let chunk: AVAudioFrameCount = 4096
    return AsyncStream { continuation in
        Task.detached {
            let (file, converter) = box.value
            let rate = file.processingFormat.sampleRate
            let limit = maxSeconds.map { AVAudioFramePosition($0 * rate) } ?? file.length
            while file.framePosition < min(file.length, limit) {
                guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { break }
                let remaining = AVAudioFrameCount(min(AVAudioFramePosition(chunk), limit - file.framePosition))
                do { try file.read(into: buf, frameCount: remaining) } catch { break }
                if buf.frameLength == 0 { break }
                if let out = converter.convert(buf) { continuation.yield(AnalyzerInput(buffer: out)) }
                if realtime { try? await Task.sleep(for: .seconds(Double(buf.frameLength) / rate)) }
            }
            onEnd?()
            continuation.finish()
        }
    }
}

/// Microphone capture. Optionally converts for the analyzer and/or writes a WAV.
final class MicCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var wav: AVAudioFile?
    private(set) var level: Float = 0

    func start(target: AVAudioFormat?, wavURL: URL?) throws -> AsyncStream<AnalyzerInput> {
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0 else { throw SpikeError("No microphone input available") }
        if let wavURL { wav = try AVAudioFile(forWriting: wavURL, settings: inFormat.settings) }
        let converter = target.flatMap { BufferConverter(from: inFormat, to: $0) }

        var cont: AsyncStream<AnalyzerInput>.Continuation!
        let stream = AsyncStream<AnalyzerInput> { cont = $0 }
        continuation = cont

        input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [self] buffer, _ in
            if let ch = buffer.floatChannelData?[0] {
                var peak: Float = 0
                for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(ch[i])) }
                level = peak
            }
            try? wav?.write(from: buffer)
            if let converter, let out = converter.convert(buffer) {
                continuation?.yield(AnalyzerInput(buffer: out))
            }
        }
        engine.prepare()
        try engine.start()
        return stream
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation?.finish()
        wav = nil
    }
}

func requestMicAccess() async throws {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: return
    case .notDetermined:
        if await AVCaptureDevice.requestAccess(for: .audio) { return }
        fallthrough
    default:
        throw SpikeError("Microphone access denied. Enable it for your terminal in System Settings > Privacy & Security > Microphone.")
    }
}

final class Unchecked<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

struct SpikeError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}
