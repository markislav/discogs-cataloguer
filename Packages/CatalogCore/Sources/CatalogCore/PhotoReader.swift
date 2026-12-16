import Foundation

/// One photo, prepared on the phone.
public struct PhotoInput: Sendable {
    public let label: String
    public let jpeg: Data
    public init(label: String, jpeg: Data) { self.label = label; self.jpeg = jpeg }
}

public protocol PhotoReading: Sendable {
    /// Shown to the owner ("Read by Gemini").
    var name: String { get }
    /// Reads printed facts off the photos. Returns the facts and the cost in US dollars.
    func read(_ photos: [PhotoInput], format: MediaFormat) async throws -> (ItemFacts, Double)
}

extension PhotoReading {
    public var name: String { "AI" }
}

/// A single Claude call (Claude Haiku by default) that transcribes what is printed on the item
/// into structured fields. No conversation, no tools, no Discogs data sent to the model:
/// matching is done on the phone. Typically ~$0.001 per item.
public struct ClaudePhotoReader: PhotoReading {
    public var name: String { "Claude" }
    let client: AnthropicClient
    public init(client: AnthropicClient) { self.client = client }

    /// USD per million tokens (input, output) for cost display. Claude Haiku 5.5 list price for prompts ≤100K tokens.
    public static func prices(for model: String) -> (Double, Double) {
        if model.hasPrefix("claude-haiku-5-5") { return (0.10, 0.50) }
        if model.hasPrefix("claude-sonnet-5") { return (2, 10) }
        if model.hasPrefix("claude-opus-5-5") { return (4, 20) }
        return (5, 25)
    }

    static let instructions = """
    Transcribe what is printed on this physical music/video item (record sleeve, label, CD, cassette, DVD) \
    so it can be matched to Discogs. Only report text you can actually read; use "" or [] when unsure. \
    catalog_numbers: as printed (spine, back, label). barcodes: digits only. matrix_runout: text etched or \
    stamped in a vinyl runout or CD inner ring. country: the Discogs country name (e.g. UK, US, Germany, \
    Japan, Europe, France, Canada) only if printed ("Made in…", "Printed in…"). year: four digits from ℗/© \
    if visible. format: one of Vinyl, CD, Cassette, DVD, or "".
    """

    static let schema: JSONValue = [
        "type": "object",
        "additionalProperties": false,
        "properties": [
            "artist": ["type": "string"],
            "title": ["type": "string"],
            "label": ["type": "string"],
            "catalog_numbers": ["type": "array", "items": ["type": "string"]],
            "barcodes": ["type": "array", "items": ["type": "string"]],
            "matrix_runout": ["type": "array", "items": ["type": "string"]],
            "country": ["type": "string"],
            "year": ["type": "string"],
            "format": ["type": "string", "enum": ["Vinyl", "CD", "Cassette", "DVD", ""]],
        ],
        "required": ["artist", "title", "label", "catalog_numbers", "barcodes", "matrix_runout", "country", "year", "format"],
    ]

    public func read(_ photos: [PhotoInput], format: MediaFormat) async throws -> (ItemFacts, Double) {
        var content: [JSONValue] = []
        for p in photos {
            content.append(Content.text(p.label))
            content.append(Content.jpeg(p.jpeg))
        }
        var prompt = Self.instructions
        if let f = format.discogsName { prompt += "\nThe owner says the format is \(f)." }
        content.append(Content.text(prompt))

        let response = try await client.createMessage([
            "max_tokens": 4000,
            "output_config": ["effort": "low", "format": ["type": "json_schema", "schema": Self.schema]],
            "messages": [["role": "user", "content": .array(content)]],
        ])
        let cost = Self.cost(response, model: client.model)
        switch response["stop_reason"]?.string {
        case "refusal":
            throw AnthropicError.refusal(category: response["stop_details"]?["category"]?.string,
                                         explanation: response["stop_details"]?["explanation"]?.string)
        case "max_tokens": throw AnthropicError.truncated
        default: break
        }
        guard let text = response["content"]?.array?.first(where: { $0["type"]?.string == "text" })?["text"]?.string,
              let json = try? JSONValue.parse(Data(text.utf8)) else { throw AnthropicError.malformedResponse }
        return (Self.facts(json), cost)
    }

    static func facts(_ j: JSONValue) -> ItemFacts {
        ItemFacts(artist: j["artist"]?.string ?? "", title: j["title"]?.string ?? "", label: j["label"]?.string ?? "",
                  catalogNumbers: j["catalog_numbers"]?.stringArray ?? [], barcodes: j["barcodes"]?.stringArray ?? [],
                  matrix: j["matrix_runout"]?.stringArray ?? [], country: j["country"]?.string ?? "",
                  year: j["year"]?.string ?? "", format: j["format"]?.string ?? "")
    }

    static func cost(_ response: JSONValue, model: String) -> Double {
        let (inP, outP) = prices(for: model)
        let u = response["usage"]
        let input = Double(u?["input_tokens"]?.int ?? 0)
            + Double(u?["cache_creation_input_tokens"]?.int ?? 0) * 1.25
            + Double(u?["cache_read_input_tokens"]?.int ?? 0) * 0.1
        let output = Double(u?["output_tokens"]?.int ?? 0)
        return (input * inP + output * outP) / 1_000_000
    }
}
