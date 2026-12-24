@preconcurrency import AVFoundation
import Foundation

/// A converted chunk of microphone audio.
public struct CapturedBuffer: @unchecked Sendable {
    public let buffer: AVAudioPCMBuffer
}

public enum AudioCaptureError: Error, Sendable, Equatable {
    case noInputDevice
    case cannotConvert
    case microphoneDenied
}

public enum MicrophoneAccess: Sendable {
    case granted, notDetermined, denied

    public static var current: MicrophoneAccess {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Asks the system if undecided. Returns true when access is granted.
    public static func request() async -> Bool {
        switch current {
        case .granted: true
        case .denied: false
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        }
    }
}

/// Captures the default microphone, converts to the requested format and reports input level.
/// If the audio route changes (AirPods connect, the mic is switched) it rebuilds the tap and carries on.
public final class AudioCapture: @unchecked Sendable {
    private let lock = NSLock()
    private let engine = AVAudioEngine()
    private var outputFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var continuation: AsyncStream<CapturedBuffer>.Continuation?
    private var onLevel: (@Sendable (Float) -> Void)?
    private var observer: NSObjectProtocol?
    private var running = false
    private var deviceUID: String?

    public init() {}

    /// Starts capturing. Buffers arrive in `outputFormat`. Audio is buffered until read.
    /// - Parameter deviceUID: microphone to use, or nil for the system default. A device that is
    ///   no longer connected falls back to the default.
    public func start(
        outputFormat: AVAudioFormat,
        deviceUID: String? = nil,
        onLevel: @escaping @Sendable (Float) -> Void
    ) throws -> AsyncStream<CapturedBuffer> {
        var cont: AsyncStream<CapturedBuffer>.Continuation!
        let stream = AsyncStream<CapturedBuffer> { cont = $0 }

        lock.lock()
        self.outputFormat = outputFormat
        self.deviceUID = deviceUID
        self.continuation = cont
        self.onLevel = onLevel
        running = true
        lock.unlock()

        do {
            try installTapAndStart()
        } catch {
            stop()
            throw error
        }

        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in self?.restartAfterRouteChange() }
        return stream
    }

    public func stop() {
        lock.lock()
        let wasRunning = running
        running = false
        let cont = continuation
        continuation = nil
        onLevel = nil
        lock.unlock()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if wasRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        cont?.finish()
    }

    private func installTapAndStart() throws {
        let input = engine.inputNode
        #if os(macOS)
        lock.lock()
        let uid = deviceUID
        lock.unlock()
        if let uid, let id = InputDevices.deviceID(forUID: uid) {
            try? input.auAudioUnit.setDeviceID(id)
        }
        #endif
        let inFormat = input.outputFormat(forBus: 0)
        guard inFormat.sampleRate > 0, inFormat.channelCount > 0 else { throw AudioCaptureError.noInputDevice }
        lock.lock()
        let target = outputFormat
        lock.unlock()
        guard let target, let conv = AVAudioConverter(from: inFormat, to: target) else {
            throw AudioCaptureError.cannotConvert
        }
        lock.lock()
        converter = conv
        lock.unlock()

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [weak self] buffer, _ in
            self?.handle(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    private func restartAfterRouteChange() {
        lock.lock()
        let isRunning = running
        lock.unlock()
        guard isRunning else { return }
        engine.stop()
        do {
            try installTapAndStart()
        } catch {
            stop() // ends the stream; the session will finish with what it has
        }
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let conv = converter
        let target = outputFormat
        let cont = continuation
        let level = onLevel
        lock.unlock()
        guard let conv, let target, let cont else { return }

        if let level, let ch = buffer.floatChannelData?[0] {
            var sum: Float = 0
            let n = Int(buffer.frameLength)
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = n > 0 ? (sum / Float(n)).squareRoot() : 0
            // Map roughly -60 dB...0 dB to 0...1.
            let db = 20 * log10(max(rms, 1e-6))
            level(min(max((db + 60) / 60, 0), 1))
        }

        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        nonisolated(unsafe) var supplied = false
        var error: NSError?
        let status = conv.convert(to: out, error: &error) { _, outStatus in
            if supplied {
                outStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return buffer
        }
        if status != .error, out.frameLength > 0 { cont.yield(CapturedBuffer(buffer: out)) }
    }
}
