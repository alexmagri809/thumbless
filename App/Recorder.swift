import AVFoundation
import QuartzCore

/// Buffers microphone audio as 16 kHz mono floats while recording. `process` runs on the audio thread.
final class Recorder {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var recording = false
    private var converter: AVAudioConverter?
    private var lastLevelPost: CFTimeInterval = 0
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000,
                                          channels: 1, interleaved: false)!

    func attach(to input: AVAudioInputNode, format: AVAudioFormat) {
        converter = AVAudioConverter(from: format, to: outFormat)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            self?.process(buffer)
        }
    }

    func detach(from input: AVAudioInputNode) { input.removeTap(onBus: 0) }

    func begin() { lock.withLock { samples.removeAll(keepingCapacity: true); recording = true } }

    func finish() -> [Float] {
        lock.withLock {
            recording = false
            let out = samples
            samples = []
            return out
        }
    }

    func cancel() { _ = finish() }

    /// Everything recorded so far after `offset`, without stopping.
    func snapshot(from offset: Int) -> [Float] {
        lock.withLock { offset < samples.count ? Array(samples[offset...]) : [] }
    }

    #if DEBUG
    /// Plays a file in place of the microphone, in real time, so UI tests can dictate on a simulator.
    func replay(_ url: URL) {
        Task.detached { [self] in
            guard let file = try? AVAudioFile(forReading: url) else { return }
            converter = AVAudioConverter(from: file.processingFormat, to: outFormat)
            let frames = AVAudioFrameCount(file.processingFormat.sampleRate / 10)
            while lock.withLock({ recording }) {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { return }
                do { try file.read(into: buffer, frameCount: frames) } catch { return }
                guard buffer.frameLength > 0 else { return }
                process(buffer)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }
    #endif

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard lock.withLock({ recording }), let converter = converter else { return }
        let ratio = outFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
        final class Once { var used = false }   // a box, since the SDK may mark this block @Sendable
        let once = Once()
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if once.used { status.pointee = .noDataNow; return nil }
            once.used = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, out.frameLength > 0, let data = out.floatChannelData?[0] else { return }
        let chunk = Array(UnsafeBufferPointer(start: data, count: Int(out.frameLength)))
        lock.withLock { if recording { samples.append(contentsOf: chunk) } }
        postLevel(Self.rms(chunk))
    }

    /// Feeds the keyboard's waveform about 12 times a second.
    private func postLevel(_ level: Float) {
        let now = CACurrentMediaTime()
        guard now - lastLevelPost > 0.08 else { return }
        lastLevelPost = now
        AppGroup.defaults.set(level, forKey: SharedKey.level)
        AppGroup.defaults.set(Date().timeIntervalSince1970, forKey: SharedKey.heartbeat)   // this thread is never held up
        DarwinBus.post(.state)
    }

    static func rms(_ s: [Float]) -> Float {
        guard !s.isEmpty else { return 0 }
        var sum: Float = 0
        for x in s { sum += x * x }
        return (sum / Float(s.count)).squareRoot()
    }
}
