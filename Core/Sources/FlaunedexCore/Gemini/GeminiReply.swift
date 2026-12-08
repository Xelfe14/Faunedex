import Foundation

/// A model turn as Gemini returned it: the text, and the signature of the
/// thinking behind it, which Gemini 4 wants back unchanged with that turn when
/// a conversation is replayed.
public struct GeminiReply: Sendable, Equatable {
    public let text: String
    public let thoughtSignature: String?

    public init(text: String, thoughtSignature: String? = nil) {
        self.text = text
        self.thoughtSignature = thoughtSignature
    }

    private struct Envelope: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable {
                    let text: String?
                    let thought: Bool?
                    let thoughtSignature: String?
                }
                let parts: [Part]?
            }
            let content: Content?
        }
        let candidates: [Candidate]?
    }

    /// The answer's text, without any thought summary, trimmed; and the first
    /// signature found on its parts.
    public static func parse(_ data: Data) throws -> GeminiReply {
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch {
            throw FlaunedexNetworkError.decoding("Gemini envelope: \(error)")
        }
        let parts = envelope.candidates?.first?.content?.parts ?? []
        let text = parts
            .filter { $0.thought != true }
            .compactMap(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw FlaunedexNetworkError.decoding("Gemini returned no answer") }
        return GeminiReply(text: text, thoughtSignature: parts.lazy.compactMap(\.thoughtSignature).first)
    }
}

/// A photo sent inline with a message.
public struct InlineImage: Sendable, Equatable {
    public var base64: String
    public var mimeType: String

    public init(base64: String, mimeType: String = "image/jpeg") {
        self.base64 = base64
        self.mimeType = mimeType
    }

    var part: JSONValue {
        .obj([("inlineData", .obj([("mimeType", .str(mimeType)), ("data", .str(base64))]))])
    }
}

/// A conversation as Gemini's `contents`: the turns so far, in order, then the
/// new question. `leading` parts (a briefing, a photo) open the first user turn;
/// a model turn carries its thought signature back.
public enum GeminiConversation {
    /// `images` are photos sent with earlier user turns, by turn id, and
    /// `questionImages` those sent with the question; each goes just before
    /// the text it came with.
    public static func contents(history: [ChatTurn], question: String, leading: [JSONValue] = [],
                                images: [UUID: [InlineImage]] = [:],
                                questionImages: [InlineImage] = []) -> [JSONValue] {
        let ask = ChatTurn(role: .user, text: question)
        let turns = history + [ask]
        return turns.enumerated().map { index, turn in
            var parts: [JSONValue] = index == 0 ? leading : []
            let attached = turn.id == ask.id ? questionImages : (turn.role == .user ? images[turn.id] ?? [] : [])
            parts += attached.map(\.part)
            var text: [(String, JSONValue)] = [("text", .str(turn.text))]
            if turn.role == .model, let signature = turn.thoughtSignature {
                text.append(("thoughtSignature", .str(signature)))
            }
            parts.append(.obj(text))
            return .obj([
                ("role", .str(turn.role == .user ? "user" : "model")),
                ("parts", .arr(parts)),
            ])
        }
    }

    /// POST `body` to `model` and read the reply.
    static func send(_ body: JSONValue, model: String, apiKey: String, http: HTTPClient) async throws -> Data {
        guard !apiKey.isEmpty else { throw FlaunedexNetworkError.missingAPIKey }
        var request = URLRequest(url: GeminiIdentificationService.endpointURL(model: model))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try body.encoded()
        let (data, response) = try await http.data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            throw FlaunedexNetworkError.badStatus(response.statusCode)
        }
        return data
    }
}
