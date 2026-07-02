import Foundation

/// Orchestrates the FlowVoice dictation flow, provider-agnostic:
///
///     audio ──▶ TranscriptionProvider ──▶ (needsCleanup?) ──▶ CleanupProvider ──▶ result
///
/// The capture layer (mic) and the sink (text injection) live in the platform
/// apps; this type owns only the STT → cleanup transformation so it can be
/// unit-tested and reused verbatim on macOS and iOS.
public struct DictationPipeline: Sendable {
    public struct Options: Sendable {
        /// Run the cleanup LLM only when the transcript looks messy.
        public var cleanupWhenNeededOnly: Bool
        /// If true, a cleanup failure falls back to raw text instead of throwing.
        public var tolerateCleanupFailure: Bool

        public init(cleanupWhenNeededOnly: Bool = true, tolerateCleanupFailure: Bool = true) {
            self.cleanupWhenNeededOnly = cleanupWhenNeededOnly
            self.tolerateCleanupFailure = tolerateCleanupFailure
        }

        public static let `default` = Options()
    }

    private let transcriber: TranscriptionProvider
    private let cleaner: CleanupProvider?
    private let options: Options

    public init(
        transcriber: TranscriptionProvider,
        cleaner: CleanupProvider? = nil,
        options: Options = .default
    ) {
        self.transcriber = transcriber
        self.cleaner = cleaner
        self.options = options
    }

    /// Transcribe `clip`, optionally clean it up, and return the text to inject.
    public func run(_ clip: AudioClip, context: DictationContext = .empty) async throws -> DictationResult {
        guard !clip.pcm16.isEmpty else { throw DictationError.emptyAudio }

        let transcript = try await transcriber.transcribe(clip, context: context)
        let raw = transcript.rawText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let cleaner, !raw.isEmpty else {
            return DictationResult(
                cleanedText: raw, rawText: raw, didCleanup: false,
                sttLatency: transcript.latency, cleanupLatency: 0
            )
        }

        if options.cleanupWhenNeededOnly && !CleanupHeuristic.needsCleanup(raw) {
            return DictationResult(
                cleanedText: raw, rawText: raw, didCleanup: false,
                sttLatency: transcript.latency, cleanupLatency: 0
            )
        }

        let start = Date().timeIntervalSince1970
        do {
            let cleaned = try await cleaner.cleanup(raw, context: context)
            return DictationResult(
                cleanedText: cleaned, rawText: raw, didCleanup: true,
                sttLatency: transcript.latency,
                cleanupLatency: Date().timeIntervalSince1970 - start
            )
        } catch {
            if options.tolerateCleanupFailure {
                return DictationResult(
                    cleanedText: raw, rawText: raw, didCleanup: false,
                    sttLatency: transcript.latency,
                    cleanupLatency: Date().timeIntervalSince1970 - start
                )
            }
            throw error
        }
    }
}
