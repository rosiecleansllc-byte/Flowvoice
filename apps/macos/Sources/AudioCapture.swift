#if os(macOS)
import AVFoundation
import FlowVoiceCore

/// Captures microphone audio and converts it to the 16 kHz mono 16-bit PCM
/// `AudioClip` that `FlowVoiceCore` expects.
///
/// Usage: `start()` on hotkey-down, `stop()` on hotkey-up to get the clip.
public final class AudioCapture {

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var buffer = Data()
    private let targetSampleRate: Double = 16_000
    private let lock = NSLock()

    public init() {}

    /// Begin tapping the input node. Assumes mic permission was granted.
    public func start() throws {
        lock.lock(); buffer.removeAll(keepingCapacity: true); lock.unlock()

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: true
        ) else { throw DictationError.providerUnavailable("bad output format") }

        converter = AVAudioConverter(from: inputFormat, to: outputFormat)

        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] pcmBuffer, _ in
            self?.append(pcmBuffer, outputFormat: outputFormat)
        }
        engine.prepare()
        try engine.start()
    }

    /// Stop capture and return the accumulated clip.
    @discardableResult
    public func stop() -> AudioClip {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.lock(); let data = buffer; lock.unlock()
        return AudioClip(pcm16: data, sampleRate: Int(targetSampleRate), channels: 1)
    }

    private func append(_ pcmBuffer: AVAudioPCMBuffer, outputFormat: AVAudioFormat) {
        guard let converter else { return }
        let ratio = targetSampleRate / pcmBuffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(pcmBuffer.frameLength) * ratio) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return pcmBuffer
        }
        guard error == nil, let channel = out.int16ChannelData else { return }

        let byteCount = Int(out.frameLength) * MemoryLayout<Int16>.size
        let chunk = Data(bytes: channel[0], count: byteCount)
        lock.lock(); buffer.append(chunk); lock.unlock()
    }
}
#endif
