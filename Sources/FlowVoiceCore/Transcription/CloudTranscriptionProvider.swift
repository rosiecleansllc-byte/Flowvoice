import Foundation

/// Cloud STT via an OpenAI-compatible transcription endpoint
/// (Whisper API or `gpt-4o-transcribe`). Uploads the clip as a WAV multipart
/// body and returns the transcript text.
///
/// NOTE: audio leaves the device on this path. The pipeline only selects it
/// when the user explicitly opts into cloud transcription.
public struct CloudTranscriptionProvider: TranscriptionProvider {
    public let identifier: String

    private let endpoint: URL
    private let apiKey: String
    private let model: String
    private let session: URLSession

    public init(
        endpoint: URL = URL(string: "https://api.openai.com/v1/audio/transcriptions")!,
        apiKey: String,
        model: String = "gpt-4o-transcribe",
        session: URLSession = .shared
    ) {
        self.identifier = "cloud-\(model)"
        self.endpoint = endpoint
        self.apiKey = apiKey
        self.model = model
        self.session = session
    }

    public func isAvailable() async -> Bool { !apiKey.isEmpty }

    public func transcribe(_ clip: AudioClip, context: DictationContext) async throws -> Transcript {
        guard !clip.pcm16.isEmpty else { throw DictationError.emptyAudio }
        guard !apiKey.isEmpty else { throw DictationError.providerUnavailable("missing API key") }

        let start = Date().timeIntervalSince1970
        let boundary = "flowvoice-\(UUID().uuidString)"
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.multipartBody(
            wav: WAVEncoder.encode(clip),
            model: model,
            prompt: context.vocabularyHints.joined(separator: ", "),
            boundary: boundary
        )

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let body = String(data: data, encoding: .utf8) ?? "<binary>"
                throw DictationError.transcriptionFailed("HTTP error: \(body)")
            }
            let decoded = try JSONDecoder().decode(TranscriptionResponse.self, from: data)
            return Transcript(
                rawText: decoded.text,
                confidence: nil,
                latency: Date().timeIntervalSince1970 - start
            )
        } catch let error as DictationError {
            throw error
        } catch {
            throw DictationError.transcriptionFailed(String(describing: error))
        }
    }

    private struct TranscriptionResponse: Decodable { let text: String }

    private static func multipartBody(wav: Data, model: String, prompt: String, boundary: String) -> Data {
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        field("model", model)
        if !prompt.isEmpty { field("prompt", prompt) }
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(wav)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }
}

/// Minimal 16-bit PCM → WAV wrapper (adds a 44-byte RIFF header).
enum WAVEncoder {
    static func encode(_ clip: AudioClip) -> Data {
        let byteRate = clip.sampleRate * clip.channels * 2
        let blockAlign = clip.channels * 2
        let dataSize = clip.pcm16.count
        var header = Data()
        func str(_ s: String) { header.append(s.data(using: .ascii)!) }
        func u32(_ v: UInt32) { var x = v.littleEndian; header.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; header.append(Data(bytes: &x, count: 2)) }
        str("RIFF"); u32(UInt32(36 + dataSize)); str("WAVE")
        str("fmt "); u32(16); u16(1); u16(UInt16(clip.channels))
        u32(UInt32(clip.sampleRate)); u32(UInt32(byteRate)); u16(UInt16(blockAlign)); u16(16)
        str("data"); u32(UInt32(dataSize))
        return header + clip.pcm16
    }
}
