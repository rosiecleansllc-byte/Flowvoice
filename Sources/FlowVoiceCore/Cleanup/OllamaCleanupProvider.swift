import Foundation

/// Local LLM cleanup via Ollama's HTTP API (`/api/chat`).
///
/// Recommended model: `qwen2.5:1.5b` (Q4_K_M, ~1 GB) — big enough to clean up
/// dictation, small enough to add only ~140–250 ms. Pull it with:
///
///     ollama pull qwen2.5:1.5b
///
/// Everything stays on `localhost`; nothing leaves the machine.
public struct OllamaCleanupProvider: CleanupProvider {
    public let identifier: String

    private let baseURL: URL
    private let model: String
    private let session: URLSession

    public init(
        baseURL: URL = URL(string: "http://localhost:11434")!,
        model: String = "qwen2.5:1.5b",
        session: URLSession = .shared
    ) {
        self.identifier = "ollama-\(model)"
        self.baseURL = baseURL
        self.model = model
        self.session = session
    }

    public func isAvailable() async -> Bool {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/tags"))
        request.timeoutInterval = 2
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return false }
        return (200..<300).contains(http.statusCode)
    }

    public func cleanup(_ rawText: String, context: DictationContext) async throws -> String {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let payload = ChatRequest(
            model: model,
            stream: false,
            options: .init(temperature: 0.2),
            messages: [
                .init(role: "system", content: CleanupHeuristic.systemPrompt(for: context)),
                .init(role: "user", content: trimmed)
            ]
        )

        var request = URLRequest(url: baseURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw DictationError.cleanupFailed("Ollama HTTP error")
            }
            let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
            let cleaned = decoded.message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? trimmed : cleaned
        } catch let error as DictationError {
            throw error
        } catch {
            throw DictationError.cleanupFailed(String(describing: error))
        }
    }

    // MARK: Wire types

    private struct ChatRequest: Encodable {
        let model: String
        let stream: Bool
        let options: Options
        let messages: [Message]
        struct Options: Encodable { let temperature: Double }
    }
    private struct Message: Codable { let role: String; let content: String }
    private struct ChatResponse: Decodable { let message: Message }
}
