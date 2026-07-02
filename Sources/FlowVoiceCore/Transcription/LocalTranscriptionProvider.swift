import Foundation

/// On-device STT. In the real macOS app this wraps Parakeet (via FluidAudio)
/// or whisper.cpp (via SwiftWhisper) — both take 16 kHz mono PCM and return
/// text without anything leaving the machine.
///
/// The engine binding is a platform concern, so it is injected as a closure.
/// That keeps `FlowVoiceCore` Foundation-only and lets the app wire in the
/// real Metal-accelerated engine while tests inject a stub.
public struct LocalTranscriptionProvider: TranscriptionProvider {
    public let identifier: String

    /// Injected engine call: (pcm, sampleRate, vocabHints) -> raw text.
    private let engine: @Sendable (Data, Int, [String]) async throws -> String
    /// Injected readiness check (e.g. "is the model file present?").
    private let availability: @Sendable () async -> Bool
    private let clock: @Sendable () -> TimeInterval

    public init(
        identifier: String = "local-parakeet",
        availability: @escaping @Sendable () async -> Bool = { true },
        clock: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 },
        engine: @escaping @Sendable (Data, Int, [String]) async throws -> String
    ) {
        self.identifier = identifier
        self.availability = availability
        self.clock = clock
        self.engine = engine
    }

    public func isAvailable() async -> Bool { await availability() }

    public func transcribe(_ clip: AudioClip, context: DictationContext) async throws -> Transcript {
        guard !clip.pcm16.isEmpty else { throw DictationError.emptyAudio }
        let start = clock()
        do {
            let text = try await engine(clip.pcm16, clip.sampleRate, context.vocabularyHints)
            return Transcript(rawText: text, confidence: nil, latency: clock() - start)
        } catch {
            throw DictationError.transcriptionFailed(String(describing: error))
        }
    }
}
