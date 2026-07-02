import Foundation

/// Raw captured audio handed to a `TranscriptionProvider`.
///
/// FlowVoice standardizes on 16 kHz mono 16-bit PCM — the format every STT
/// engine in the plan (Parakeet, whisper.cpp, faster-whisper, cloud Whisper)
/// accepts without resampling. The macOS capture layer (AVAudioEngine)
/// produces exactly this.
public struct AudioClip: Sendable {
    /// Little-endian 16-bit signed PCM samples, mono.
    public let pcm16: Data
    /// Samples per second. Default 16 kHz.
    public let sampleRate: Int
    /// Channel count. FlowVoice uses mono.
    public let channels: Int

    public init(pcm16: Data, sampleRate: Int = 16_000, channels: Int = 1) {
        self.pcm16 = pcm16
        self.sampleRate = sampleRate
        self.channels = channels
    }

    /// Approximate clip duration in seconds (2 bytes/sample, mono).
    public var durationSeconds: Double {
        guard sampleRate > 0, channels > 0 else { return 0 }
        let frames = pcm16.count / (2 * channels)
        return Double(frames) / Double(sampleRate)
    }
}

/// Context read from around the cursor / active app, used to improve
/// transcription and formatting. Populated on macOS via the Accessibility API.
///
/// Wispr Flow sends this to the cloud; FlowVoice keeps it local by default and
/// only forwards it when a cloud provider is explicitly selected.
public struct DictationContext: Sendable {
    /// Bundle id / name of the frontmost app (e.g. "com.apple.MobileSMS").
    public let appIdentifier: String?
    /// A limited amount of text immediately before the cursor.
    public let textBeforeCursor: String?
    /// Proper nouns / domain terms scraped from the screen to bias the STT.
    public let vocabularyHints: [String]

    public init(
        appIdentifier: String? = nil,
        textBeforeCursor: String? = nil,
        vocabularyHints: [String] = []
    ) {
        self.appIdentifier = appIdentifier
        self.textBeforeCursor = textBeforeCursor
        self.vocabularyHints = vocabularyHints
    }

    public static let empty = DictationContext()
}

/// Output of the speech-to-text stage — the *raw* transcript, pre-cleanup.
public struct Transcript: Sendable {
    public let rawText: String
    /// 0...1 model confidence, if the engine reports it.
    public let confidence: Double?
    /// Wall-clock time the STT stage took.
    public let latency: TimeInterval

    public init(rawText: String, confidence: Double? = nil, latency: TimeInterval = 0) {
        self.rawText = rawText
        self.confidence = confidence
        self.latency = latency
    }
}

/// Final result handed to the text injector: what to type, plus the raw text so
/// the UI can offer "Undo AI edit" (mirroring Wispr's Smart Formatting undo).
public struct DictationResult: Sendable {
    public let cleanedText: String
    public let rawText: String
    /// True when the cleanup stage actually ran (vs. raw passed through).
    public let didCleanup: Bool
    public let sttLatency: TimeInterval
    public let cleanupLatency: TimeInterval

    public var totalLatency: TimeInterval { sttLatency + cleanupLatency }

    public init(
        cleanedText: String,
        rawText: String,
        didCleanup: Bool,
        sttLatency: TimeInterval,
        cleanupLatency: TimeInterval
    ) {
        self.cleanedText = cleanedText
        self.rawText = rawText
        self.didCleanup = didCleanup
        self.sttLatency = sttLatency
        self.cleanupLatency = cleanupLatency
    }
}

/// Errors surfaced by the pipeline and its providers.
public enum DictationError: Error, Sendable {
    case emptyAudio
    case transcriptionFailed(String)
    case cleanupFailed(String)
    case providerUnavailable(String)
}
