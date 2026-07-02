import Foundation

/// The "Wispr magic": an LLM pass that turns a raw transcript into clean,
/// well-formatted text (remove filler/stutters, fix punctuation & casing,
/// format lists) without changing meaning.
public protocol CleanupProvider: Sendable {
    var identifier: String { get }
    func isAvailable() async -> Bool

    /// Return polished text for `rawText`. `context` lets the provider adapt
    /// per app (e.g. drop the trailing period in chat apps).
    func cleanup(_ rawText: String, context: DictationContext) async throws -> String
}

/// Decides whether the (latency-costly) cleanup LLM is worth running.
///
/// Trick borrowed from `local-dictation`: skip the model when speech is
/// already clean, so most utterances pay zero cleanup latency and only messy
/// ones (filler words, stutters, run-ons) invoke the LLM.
public enum CleanupHeuristic {
    /// Filler / hesitation markers that signal a transcript needs cleanup.
    static let fillers = ["um", "uh", "erm", "like", "you know", "i mean", "sort of", "kind of"]

    /// True if `text` looks messy enough to warrant an LLM cleanup pass.
    public static func needsCleanup(_ text: String) -> Bool {
        let lower = text.lowercased()
        let words = lower.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        guard !words.isEmpty else { return false }

        // Filler words present.
        if words.contains(where: { fillers.contains($0) }) { return true }
        if fillers.contains(where: { $0.contains(" ") && lower.contains($0) }) { return true }

        // Repeated adjacent words ("the the", "I I").
        for i in 1..<max(words.count, 1) where i < words.count && words[i] == words[i - 1] {
            return true
        }

        // Long run-on with no sentence punctuation at all.
        if words.count > 25 && !text.contains(where: { ".!?".contains($0) }) { return true }

        return false
    }

    /// System prompt shared by every cleanup provider. Kept in Core so local
    /// and cloud behave identically.
    public static func systemPrompt(for context: DictationContext) -> String {
        var p = """
        You clean up raw voice-dictation transcripts. Rules:
        - Remove filler words, stutters, false starts, and repeated words.
        - Fix punctuation, capitalization, and obvious grammar.
        - Preserve the speaker's meaning and wording; do NOT summarize, answer, \
        or add content.
        - Output ONLY the cleaned text — no preamble, quotes, or commentary.
        """
        if let app = context.appIdentifier, Self.isChatApp(app) {
            p += "\n- This is a chat message: do not end with a trailing period."
        }
        return p
    }

    static func isChatApp(_ id: String) -> Bool {
        let chat = ["MobileSMS", "imessage", "slack", "whatsapp", "discord",
                    "telegram", "signal", "teams"]
        let lower = id.lowercased()
        return chat.contains { lower.contains($0) }
    }
}
