import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AnthropicError: LocalizedError, Equatable {
    case missingAPIKey
    case http(status: Int, type: String?, message: String)
    case refusal(category: String?, explanation: String?)
    case truncated
    case malformedResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "No Anthropic API key is set. Add one in Settings."
        case let .http(status, type, message): return "Claude API error \(status)\(type.map { " (\($0))" } ?? ""): \(message)"
        case let .refusal(category, explanation):
            return "Claude declined this request" + (category.map { " (\($0))" } ?? "") + (explanation.map { ": \($0)" } ?? ".")
        case .truncated: return "Claude's reply was cut off (max_tokens). Try again."
        case .malformedResponse: return "Unexpected response from the Claude API."
        }
    }
}

/// Raw-HTTP client for the Claude Messages API (there is no official Swift SDK).
public struct AnthropicClient: Sendable {
    /// Cheapest current model; it only has to read text off photos.
    public static let defaultModel = "claude-haiku-5-5"

    public var apiKey: String
    public var model: String
    public var baseURL: URL
    public var maxRetries: Int
    let transport: HTTPTransport

    public init(apiKey: String,
                model: String = AnthropicClient.defaultModel,
                baseURL: URL = URL(string: "https://api.anthropic.com")!,
                maxRetries: Int = 3,
                transport: HTTPTransport = URLSessionTransport()) {
        self.apiKey = apiKey
        self.model = model
        self.baseURL = baseURL
        self.maxRetries = maxRetries
        self.transport = transport
    }

    /// POST /v1/messages. `body` must not contain `model`; it is added here.
    /// On models that support it, server-side refusal fallbacks are enabled (`fallbacks: "default"`).
    /// Claude Haiku has no server-side fallback, so a refusal there surfaces as `.refusal`.
    public func createMessage(_ body: [String: JSONValue]) async throws -> JSONValue {
        guard !apiKey.isEmpty else { throw AnthropicError.missingAPIKey }

        var payload = body
        payload["model"] = .string(model)
        let fallbacks = !model.hasPrefix("claude-haiku")
        if fallbacks { payload["fallbacks"] = "default" }

        var request = URLRequest(url: baseURL.appendingPathComponent("v1/messages"))
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        if fallbacks { request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONValue.object(payload).data()

        var attempt = 0
        while true {
            let (data, response) = try await transport.send(request)
            if (200..<300).contains(response.statusCode) {
                return try JSONValue.parse(data)
            }
            let retryable = [408, 409, 429, 500, 502, 503, 504, 529].contains(response.statusCode)
            if retryable && attempt < maxRetries {
                attempt += 1
                let retryAfter = (response.value(forHTTPHeaderField: "retry-after")).flatMap(Double.init)
                await sleepSeconds(retryAfter ?? pow(2, Double(attempt)))
                continue
            }
            let err = try? JSONValue.parse(data)
            throw AnthropicError.http(status: response.statusCode,
                                      type: err?["error"]?["type"]?.string,
                                      message: err?["error"]?["message"]?.string ?? String(decoding: data, as: UTF8.self))
        }
    }
}

// MARK: - Content block helpers

public enum Content {
    public static func text(_ s: String) -> JSONValue { ["type": "text", "text": .string(s)] }

    public static func jpeg(_ data: Data) -> JSONValue {
        ["type": "image",
         "source": ["type": "base64", "media_type": "image/jpeg", "data": .string(data.base64EncodedString())]]
    }

    public static func toolResult(id: String, content: [JSONValue], isError: Bool = false) -> JSONValue {
        var o: [String: JSONValue] = ["type": "tool_result", "tool_use_id": .string(id), "content": .array(content)]
        if isError { o["is_error"] = true }
        return .object(o)
    }

    public static func toolResult(id: String, text: String, isError: Bool = false) -> JSONValue {
        toolResult(id: id, content: [Content.text(text)], isError: isError)
    }
}
