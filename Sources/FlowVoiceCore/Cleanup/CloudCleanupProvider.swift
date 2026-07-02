import Foundation

/// Cloud LLM cleanup via the Anthropic Messages API (Claude) — the default
/// cloud choice; use a fast model such as Claude Haiku for low latency.
///
/// Swap `endpoint`/headers/wire-types for OpenAI's `/v1/chat/completions` if
/// you prefer GPT; the `CleanupProvider` contract is identical either way.
public struct CloudCleanupProvider: CleanupProvider {
    public let identifier: String

    private let endpoint: URL
    private let apiKey: String
    private let model: String
    private let anthropicVersion: String
    private let session: URLSession

    public init(
        endpoint: URL = URL(string: "https://api.anthropic.com/v1/messages")!,
        apiKey: String,
        model: String = "claude-haiku-4-5-20251001",
        anthropicVersion: String = "2023-06-01",
        session: URLSession = .shared
    ) {
        self.identifier = "cloud-\(model)"
        self.endpoint = endpoint
        self.apiKey = apiKey
        self.model = model
        self.anthropicVersion = anthropicVersion
        self.session = session
    }

    public func isAvailable() async -> Bool { !apiKey.isEmpty }

    public func cleanup(_ rawText: String, context: DictationContext) async throws -> String {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard !apiKey.isEmpty else { throw DictationError.providerUnavailable("missing API key") }

        let payload = MessagesRequest(
            model: model,
            max_tokens: 1024,
            system: CleanupHeuristic.systemPrompt(for: context),
            messages: [.init(role: "user", content: trimmed)]
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8) ?? "<binary>"
                throw DictationError.cleanupFailed("Anthropic HTTP error: \(body)")
            }
            let decoded = try JSONDecoder().decode(MessagesResponse.self, from: data)
            let cleaned = decoded.content.first?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return cleaned.isEmpty ? trimmed : cleaned
        } catch let error as DictationError {
            throw error
        } catch {
            throw DictationError.cleanupFailed(String(describing: error))
        }
    }

    // MARK: Wire types

    private struct MessagesRequest: Encodable {
        let model: String
        let max_tokens: Int
        let system: String
        let messages: [Message]
    }
    private struct Message: Encodable { let role: String; let content: String }
    private struct MessagesResponse: Decodable {
        let content: [Block]
        struct Block: Decodable { let text: String }
    }
}
