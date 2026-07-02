import Foundation

/// A speech-to-text engine. Local (Parakeet / whisper.cpp) and cloud
/// (Whisper API / GPT-4o-transcribe) implementations conform to this so the
/// pipeline is agnostic to where transcription happens.
public protocol TranscriptionProvider: Sendable {
    /// Stable identifier for logging / settings (e.g. "parakeet-tdt-v3").
    var identifier: String { get }

    /// True if the engine can run right now (model downloaded, server reachable).
    func isAvailable() async -> Bool

    /// Transcribe a full clip. FlowVoice follows Wispr's design: capture the
    /// whole utterance, then transcribe once — no token-by-token streaming to
    /// the UI. `context` may bias the decode (vocabulary hints, prior text).
    func transcribe(_ clip: AudioClip, context: DictationContext) async throws -> Transcript
}

public extension TranscriptionProvider {
    /// Convenience for callers that have no context to supply.
    func transcribe(_ clip: AudioClip) async throws -> Transcript {
        try await transcribe(clip, context: .empty)
    }
}
