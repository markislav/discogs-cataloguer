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

/// Raw-HTTP client for the Gemini API's free tier (a key from Google AI Studio with no billing,
/// so it can never charge).
public struct GeminiClient: Sendable {
    /// Google's alias for its current Flash-Lite model: the free tier allows far more of these a day
    /// (hundreds) than of full Flash (tens), and reading printed text is well within it.
    public static let defaultModel = "gemini-flash-lite-latest"
    /// Tried if the alias isn't offered to this key.
    static let fallbackModel = "gemini-2.5-flash-lite"
    /// The free tier allows only a handful of requests a minute.
    static let limiter = RateLimiter(capacity: 4, perSecond: 0.15)

    let apiKey: String
    let model: String
    let baseURL: URL
    let transport: HTTPTransport

    public init(apiKey: String, model: String = GeminiClient.defaultModel,
                baseURL: URL = URL(string: "https://generativelanguage.googleapis.com")!,
                transport: HTTPTransport = URLSessionTransport()) {
        self.apiKey = apiKey; self.model = model; self.baseURL = baseURL; self.transport = transport
    }

    /// One request with structured JSON output; returns the parsed JSON the model wrote.
    public func generateJSON(parts: [JSONValue], schema: JSONValue) async throws -> JSONValue {
        guard !apiKey.isEmpty else { throw GeminiError.missingAPIKey }
        let body: JSONValue = [
            "contents": [["role": "user", "parts": .array(parts)]],
            "generationConfig": ["responseMimeType": "application/json", "responseSchema": schema, "temperature": 0],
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
        return json
    }

    static func image(_ jpeg: Data) -> JSONValue {
        ["inlineData": ["mimeType": "image/jpeg", "data": .string(jpeg.base64EncodedString())]]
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

/// Gemini reading the photos of one item: transcribes what is printed, like the Claude reader.
public struct GeminiPhotoReader: PhotoReading {
    public var name: String { "Gemini" }
    let client: GeminiClient
    public init(client: GeminiClient) { self.client = client }
    public init(apiKey: String, transport: HTTPTransport = URLSessionTransport()) {
        client = GeminiClient(apiKey: apiKey, transport: transport)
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
        var parts: [JSONValue] = []
        for p in photos {
            parts.append(["text": .string(p.label)])
            parts.append(GeminiClient.image(p.jpeg))
        }
        var prompt = ClaudePhotoReader.instructions + " " + SeenItems.scriptRule
        if let f = format.discogsName { prompt += "\nThe owner says the format is \(f)." }
        parts.append(["text": .string(prompt)])
        let json = try await client.generateJSON(parts: parts, schema: Self.schema)
        return (ClaudePhotoReader.facts(json), 0)
    }
}

/// One item Gemini saw in a photo of a shelf, a stack or a haul.
public struct SeenItem: Sendable, Equatable, Codable {
    public var artist: String
    public var title: String
    public var catno: String
    public var barcode: String
    public var format: String
    /// What a sticker or the cover says about the vinyl's colour ("Translucent 'Beer Bottle' vinyl"),
    /// or the colour of a disc seen through the sleeve. Nil or "" when nothing says.
    public var variant: String?
    /// Where it is in the photo (Vision coordinates: 0…1, origin bottom-left), when given.
    public var box: Box?
    /// True when the title isn't printed and Gemini named the album from its cover art. Often right
    /// (Be Yourself Tonight), sometimes not (Revenge called Touch), so it's shown as "looks like".
    public var titleFromArt: Bool?
    public init(artist: String, title: String, catno: String = "", barcode: String = "", format: String = "",
                variant: String? = nil, box: Box? = nil, titleFromArt: Bool? = nil) {
        self.artist = artist; self.title = title; self.catno = catno; self.barcode = barcode; self.format = format
        self.variant = variant; self.box = box; self.titleFromArt = titleFromArt
    }
    public var colour: VinylColour.Seen { VinylColour.seen(variant) }
    /// Discogs' name for the format Gemini saw ("CD", "Vinyl", "Cassette", "DVD"), if it said.
    public var discogsFormat: String? {
        let f = format.lowercased()
        if f.contains("cd") || f.contains("compact disc") { return "CD" }
        if f.contains("vinyl") || f.contains("lp") || f.contains("record") || f == "7\"" || f == "12\"" { return "Vinyl" }
        if f.contains("cassette") || f.contains("tape") { return "Cassette" }
        if f.contains("dvd") || f.contains("blu") { return "DVD" }
        return nil
    }

    /// "Artist – Title" (or whichever was read).
    public var display: String { [artist, title].filter { !$0.isEmpty }.joined(separator: " – ") }
    public var facts: ItemFacts {
        ItemFacts(artist: artist, title: title, catalogNumbers: catno.isEmpty ? [] : [catno],
                  barcodes: barcode.isEmpty ? [] : [barcode], format: discogsFormat ?? "")
    }
}

/// Gemini listing every item in one photo: one request however many items there are.
public struct SeenItems: Sendable {
    public enum Kind: Sendable { case shelf, haul }
    let client: GeminiClient
    public init(client: GeminiClient) { self.client = client }

    static let scriptRule = "Artist and title may be in any language or script: give them exactly as printed "
        + "(for example Chinese characters), and if a romanised name is also printed, give it after \" = \". Use \" = \" only for that: join several "
        + "performers with \", \" and keep a printed role in brackets, as in \"Leopold Stokowski (Conductor), Los Angeles Philharmonic Orchestra\"."

    static let schema: JSONValue = [
        "type": "OBJECT",
        "properties": [
            "items": [
                "type": "ARRAY",
                "items": [
                    "type": "OBJECT",
                    "properties": [
                        "artist": ["type": "STRING"],
                        "title": ["type": "STRING"],
                        "catalog_number": ["type": "STRING"],
                        "barcode": ["type": "STRING"],
                        "format": ["type": "STRING"],
                        "vinyl_colour": ["type": "STRING"],
                        "title_printed": ["type": "BOOLEAN"],
                        "box_2d": ["type": "ARRAY", "items": ["type": "INTEGER"]],
                    ],
                    "required": ["artist", "title", "catalog_number", "barcode", "format", "vinyl_colour", "title_printed", "box_2d"],
                ],
            ],
        ],
        "required": ["items"],
    ]

    public func read(_ jpeg: Data, kind: Kind) async throws -> [SeenItem] {
        let scene = kind == .shelf
            ? "This is a photo of a shelf or stack of music and film items (CD, record, cassette, DVD) in a shop. Most show only their spines."
            : "This is a photo of music and film items (CD, record, cassette, DVD) laid out flat, fronts or backs up."
        let prompt = """
            \(scene) List every item you can see, one entry per physical item, in order from top-left. \
            For each give the artist and title printed on it, the catalogue number and barcode digits if legible, \
            the format (Vinyl, CD, Cassette, DVD or ""), vinyl_colour: any words about the vinyl's colour or \
            variant printed on a sticker or the cover (for example "Translucent 'Beer Bottle' vinyl", \
            "Limited edition coloured vinyl", "Blue marbled"), or the colour of a disc you can see through \
            a clear sleeve, else "" (don't guess from the cover art), and box_2d: its bounding box as [ymin, xmin, ymax, xmax] \
            scaled 0-1000. Only report text you can actually read on the item; use "" when unsure, and skip items \
            with nothing legible. Don't add the record label as the artist. If the title isn't printed but you \
            recognise the cover art, you may give the title, and set title_printed to false; title_printed is \
            true only when the title is printed and legible on the item. \(Self.scriptRule)
            """
        let json = try await client.generateJSON(parts: [GeminiClient.image(jpeg), ["text": .string(prompt)]], schema: Self.schema)
        return Self.items(json)
    }

    static func items(_ json: JSONValue) -> [SeenItem] {
        (json["items"]?.array ?? []).compactMap { j in
            let artist = (j["artist"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = (j["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !artist.isEmpty || !title.isEmpty else { return nil }
            var box: Box?
            if let b = j["box_2d"]?.array?.compactMap({ $0.double }), b.count == 4, b[2] > b[0], b[3] > b[1] {
                let (ymin, xmin, ymax, xmax) = (b[0] / 1000, b[1] / 1000, b[2] / 1000, b[3] / 1000)
                box = Box(x: xmin, y: 1 - ymax, width: xmax - xmin, height: ymax - ymin)
            }
            return SeenItem(artist: artist, title: title, catno: j["catalog_number"]?.string ?? "",
                            barcode: Norm.digits(j["barcode"]?.string ?? ""), format: j["format"]?.string ?? "",
                            variant: (j["vinyl_colour"]?.string).flatMap { $0.isEmpty ? nil : $0 }, box: box,
                            titleFromArt: !title.isEmpty && j["title_printed"]?.bool == false ? true : nil)
        }
    }
}
