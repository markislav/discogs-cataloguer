import Foundation

/// Optional: one text-only Claude call (no photos) that picks shelf items she'd probably like,
/// using general music knowledge ("you love Portishead, so try Lamb") that Discogs data can't give.
/// Typically well under 0.1¢ per shelf.
public struct ClaudeTastePicker: Sendable {
    public struct Pick: Sendable, Equatable {
        public let spineId: Int
        public let reason: String
        public init(spineId: Int, reason: String) { self.spineId = spineId; self.reason = reason }
    }

    let client: AnthropicClient
    public init(client: AnthropicClient) { self.client = client }

    static let schema: JSONValue = [
        "type": "object",
        "additionalProperties": false,
        "properties": [
            "picks": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "properties": [
                        "spine_id": ["type": "integer"],
                        "reason": ["type": "string"],
                    ],
                    "required": ["spine_id", "reason"],
                ],
            ],
        ],
        "required": ["picks"],
    ]

    /// `spines`: (id, text) of spines she doesn't own. Returns picks and the cost in US dollars.
    public func pick(profile: TasteProfile, spines: [(id: Int, text: String)]) async throws -> ([Pick], Double) {
        let list = spines.prefix(150).map { "\($0.id): \($0.text)" }.joined(separator: "\n")
        let prompt = """
        A record collector is browsing a second-hand shelf of CDs/records. This is her Discogs collection:

        \(profile.summary())

        Below is the text her phone read off the spines on the shelf ("id: text"). It may contain OCR \
        errors, and some lines are not music. None of these are in her collection.

        \(list)

        Pick up to 8 she would most likely enjoy, based on artists and styles similar to what she collects. \
        Only pick ids from the list, and only real releases you recognise. For each, give a reason of at \
        most 15 words that refers to her collection (e.g. "Trip hop like your Portishead and Massive Attack"). \
        Return an empty list if nothing fits.
        """
        let response = try await client.createMessage([
            "max_tokens": 4000,
            "output_config": ["effort": "low", "format": ["type": "json_schema", "schema": Self.schema]],
            "messages": [["role": "user", "content": [Content.text(prompt)]]],
        ])
        let cost = ClaudePhotoReader.cost(response, model: client.model)
        switch response["stop_reason"]?.string {
        case "refusal":
            throw AnthropicError.refusal(category: response["stop_details"]?["category"]?.string,
                                         explanation: response["stop_details"]?["explanation"]?.string)
        case "max_tokens": throw AnthropicError.truncated
        default: break
        }
        guard let text = response["content"]?.array?.first(where: { $0["type"]?.string == "text" })?["text"]?.string,
              let json = try? JSONValue.parse(Data(text.utf8)) else { throw AnthropicError.malformedResponse }
        let valid = Set(spines.map(\.id))
        let picks = (json["picks"]?.array ?? []).compactMap { p -> Pick? in
            guard let id = p["spine_id"]?.int, valid.contains(id) else { return nil }
            return Pick(spineId: id, reason: p["reason"]?.string ?? "")
        }
        return (picks, cost)
    }
}
