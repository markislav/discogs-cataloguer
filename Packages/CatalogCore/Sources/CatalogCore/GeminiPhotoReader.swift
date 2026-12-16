import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum GeminiError: LocalizedError, Equatable {
    case missingAPIKey
    case badKey
    case quota
    case blocked(String)
    case http(status: Int, message: String)
    case malformedResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "No Gemini API key is set. Add one in Settings."
        case .badKey: return "Gemini didn't accept the API key. Check it in Settings."
        case .quota: return "Gemini's free limit is used up for now. It resets within a day."
        case .blocked(let reason): return "Gemini declined to read this photo (\(reason))."
        case let .http(status, message): return "Gemini error \(status): \(message)"
        case .malformedResponse: return "Unexpected response from Gemini."
        }
    }
}

/// Google Gemini reading the photos themselves, on the free tier of the Gemini API (no billing set
/// up, so it can never charge). Same job as the Claude reader: transcribe what is printed on the item.
public struct GeminiPhotoReader: PhotoReading {
    /// Google's alias for its current Flash model, so the app keeps working as models are replaced.
    public static let defaultModel = "gemini-flash-latest"
    /// Tried if the alias isn't offered to this key.
    static let fallbackModel = "gemini-2.5-flash"
    /// The free tier allows only a handful of requests a minute: pace a haul's items.
    static let limiter = RateLimiter(capacity: 4, perSecond: 0.12)

    public var name: String { "Gemini" }
    let apiKey: String
    let model: String
    let baseURL: URL
    let transport: HTTPTransport

    public init(apiKey: String, model: String = GeminiPhotoReader.defaultModel,
                baseURL: URL = URL(string: "https://generativelanguage.googleapis.com")!,
                transport: HTTPTransport = URLSessionTransport()) {
        self.apiKey = apiKey; self.model = model; self.baseURL = baseURL; self.transport = transport
    }

    static let schema: JSONValue = [
        "type": "OBJECT",
        "properties": [
            "artist": ["type": "STRING"],
            "title": ["type": "STRING"],
            "label": ["type": "STRING"],
            "catalog_numbers": ["type": "ARRAY", "items": ["type": "STRING"]],
            "barcodes": ["type": "ARRAY", "items": ["type": "STRING"]],
            "matrix_runout": ["type": "ARRAY", "items": ["type": "STRING"]],
            "country": ["type": "STRING"],
            "year": ["type": "STRING"],
            "format": ["type": "STRING"],
        ],
        "required": ["artist", "title", "label", "catalog_numbers", "barcodes", "matrix_runout", "country", "year", "format"],
    ]

    public func read(_ photos: [PhotoInput], format: MediaFormat) async throws -> (ItemFacts, Double) {
        guard !apiKey.isEmpty else { throw GeminiError.missingAPIKey }
        var parts: [JSONValue] = []
        for p in photos {
            parts.append(["text": .string(p.label)])
            parts.append(["inlineData": ["mimeType": "image/jpeg", "data": .string(p.jpeg.base64EncodedString())]])
        }
        var prompt = ClaudePhotoReader.instructions
            + " Artist and title may be in any language or script: give them exactly as printed (for example Chinese characters), "
            + "adding the romanised name too only if it is also printed."
        if let f = format.discogsName { prompt += "\nThe owner says the format is \(f)." }
        parts.append(["text": .string(prompt)])
        let body: JSONValue = [
            "contents": [["role": "user", "parts": .array(parts)]],
            "generationConfig": ["responseMimeType": "application/json", "responseSchema": Self.schema, "temperature": 0],
        ]

        let response: JSONValue
        do {
            response = try await generate(body, model: model)
        } catch GeminiError.http(status: 404, _) where model != Self.fallbackModel {
            response = try await generate(body, model: Self.fallbackModel)
        }

        if let reason = response["promptFeedback"]?["blockReason"]?.string { throw GeminiError.blocked(reason.lowercased()) }
        guard let candidate = response["candidates"]?[0] else { throw GeminiError.malformedResponse }
        let text = (candidate["content"]?["parts"]?.array ?? [])
            .filter { $0["thought"]?.bool != true }
            .compactMap { $0["text"]?.string }
            .joined()
        guard !text.isEmpty else {
            if let reason = candidate["finishReason"]?.string, reason != "STOP" { throw GeminiError.blocked(reason.lowercased()) }
            throw GeminiError.malformedResponse
        }
        guard let json = try? JSONValue.parse(Data(text.utf8)) else { throw GeminiError.malformedResponse }
        return (ClaudePhotoReader.facts(json), 0)
    }

    private func generate(_ body: JSONValue, model: String) async throws -> JSONValue {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1beta/models/\(model):generateContent"))
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try body.data()

        var attempt = 0
        while true {
            await Self.limiter.take()
            let (data, response) = try await transport.send(request)
            if (200..<300).contains(response.statusCode) { return try JSONValue.parse(data) }
            let error = (try? JSONValue.parse(data))?["error"]
            let message = error?["message"]?.string ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            switch response.statusCode {
            case 429: throw GeminiError.quota
            case 400 where message.localizedCaseInsensitiveContains("api key"), 401, 403: throw GeminiError.badKey
            case 500...504 where attempt < 2:
                attempt += 1
                await sleepSeconds(pow(2, Double(attempt)))
                continue
            default: throw GeminiError.http(status: response.statusCode, message: message)
            }
        }
    }
}
