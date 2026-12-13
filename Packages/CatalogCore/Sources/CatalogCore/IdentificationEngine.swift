import Foundation

// MARK: - Public types

public enum MediaFormat: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto-detect", vinyl = "Vinyl", cd = "CD", cassette = "Cassette", dvd = "DVD"
    public var id: String { rawValue }
}

/// One photo handed to Claude, with what it shows ("Front cover", "Runout side A"…).
public struct PhotoInput: Sendable {
    public let label: String
    public let jpeg: Data
    /// Barcodes decoded on-device (Vision) from this photo, if any.
    public let barcodes: [String]
    public init(label: String, jpeg: Data, barcodes: [String] = []) {
        self.label = label; self.jpeg = jpeg; self.barcodes = barcodes
    }
}

public struct FollowUpQuestion: Sendable, Equatable {
    public let question: String
    public let reason: String
    public let suggestedAnswers: [String]
    public let wantsPhoto: Bool
    public let photoHint: String?
}

public struct Identification: Sendable, Equatable {
    public enum Confidence: String, Sendable { case high, medium, low }
    public struct Alternative: Sendable, Equatable, Identifiable {
        public let releaseId: Int
        public let reason: String
        public var id: Int { releaseId }
    }
    public let releaseId: Int
    public let confidence: Confidence
    public let summary: String
    public let matchedEvidence: [String]
    public let unresolved: [String]
    public let alternatives: [Alternative]
}

public enum EngineOutcome: Sendable, Equatable {
    case question(FollowUpQuestion)
    case identified(Identification)
}

public enum EngineEvent: Sendable {
    case thinking
    case note(String)                 // visible text Claude wrote between tool calls
    case tool(String)                 // human-readable description of a lookup
    case toolFailed(String)
}

public enum EngineError: LocalizedError {
    case tooManySteps, noDecision, notWaiting
    public var errorDescription: String? {
        switch self {
        case .tooManySteps: return "Identification took too many steps. Try adding clearer photos (barcode, catalogue number, runout)."
        case .noDecision: return "Claude finished without choosing a release."
        case .notWaiting: return "The identification session is not waiting for input."
        }
    }
}

/// Abstracts the Discogs calls the agent makes, so tests can stub them.
public protocol DiscogsLookup: Sendable {
    func search(_ params: [String: String], page: Int) async throws -> JSONValue
    func releaseForModel(_ id: Int) async throws -> JSONValue
    func masterVersions(_ masterId: Int, format: String?, country: String?, page: Int) async throws -> JSONValue
}

extension DiscogsClient: DiscogsLookup {}

/// Abstracts the Messages API call for testing.
public protocol MessageSender: Sendable {
    func createMessage(_ body: [String: JSONValue]) async throws -> JSONValue
}

extension AnthropicClient: MessageSender {}

// MARK: - Engine

/// Drives a manual tool-use loop with Claude: Claude reads the photos, queries Discogs through
/// tools, and either asks the user a follow-up question (pausing the loop) or submits a
/// specific Discogs release id. The full assistant content (including thinking blocks) is
/// appended to the history unchanged on every turn.
public actor IdentificationEngine {
    private let claude: MessageSender
    private let discogs: DiscogsLookup
    private let maxSteps: Int
    private var messages: [JSONValue] = []
    /// Tool results already computed for the turn that paused, waiting to be sent with the user's answer.
    private var pendingResults: [JSONValue] = []
    /// The tool_use id we owe a result for (ask_user or submit_identification).
    private var pendingToolUseId: String?
    private var onEvent: @Sendable (EngineEvent) -> Void = { _ in }

    public init(claude: MessageSender, discogs: DiscogsLookup, maxSteps: Int = 30) {
        self.claude = claude
        self.discogs = discogs
        self.maxSteps = maxSteps
    }

    /// The conversation so far (for debugging and tests).
    public var history: [JSONValue] { messages }

    public func setEventHandler(_ handler: @escaping @Sendable (EngineEvent) -> Void) {
        onEvent = handler
    }

    /// Start a new identification from photos.
    public func start(photos: [PhotoInput], format: MediaFormat, userNotes: String) async throws -> EngineOutcome {
        messages = []
        pendingResults = []
        pendingToolUseId = nil

        var content: [JSONValue] = []
        var intro = "Identify the exact Discogs release (specific pressing/variant) of this item."
        if format != .auto { intro += "\nThe owner says the format is: \(format.rawValue)." }
        let trimmedNotes = userNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty { intro += "\nOwner's notes: \(trimmedNotes)" }
        let codes = Set(photos.flatMap(\.barcodes))
        if !codes.isEmpty {
            intro += "\nBarcodes decoded on-device from the photos: \(codes.sorted().joined(separator: ", "))"
        }
        content.append(Content.text(intro))
        for (i, p) in photos.enumerated() {
            content.append(Content.text("Photo \(i + 1): \(p.label)"))
            content.append(Content.jpeg(p.jpeg))
        }
        messages.append(["role": "user", "content": .array(content)])
        return try await runLoop()
    }

    /// Answer the pending follow-up question (text and/or extra photos).
    public func answer(_ text: String, photos: [PhotoInput] = []) async throws -> EngineOutcome {
        guard let id = pendingToolUseId else { throw EngineError.notWaiting }
        var content: [JSONValue] = [Content.text(text.isEmpty ? "(no text answer; see photos)" : text)]
        for p in photos {
            var caption = "Photo: \(p.label)"
            if !p.barcodes.isEmpty { caption += " (decoded barcodes: \(p.barcodes.joined(separator: ", ")))" }
            content.append(Content.text(caption))
            content.append(Content.jpeg(p.jpeg))
        }
        return try await resume(with: Content.toolResult(id: id, content: content))
    }

    /// The user rejected the submitted identification; send their feedback and continue.
    public func reject(feedback: String, photos: [PhotoInput] = []) async throws -> EngineOutcome {
        guard let id = pendingToolUseId else { throw EngineError.notWaiting }
        var content: [JSONValue] = [Content.text(
            "The owner says this is NOT the right release. Their feedback: \(feedback.isEmpty ? "(none)" : feedback). Keep investigating.")]
        for p in photos {
            content.append(Content.text("Photo: \(p.label)"))
            content.append(Content.jpeg(p.jpeg))
        }
        return try await resume(with: Content.toolResult(id: id, content: content, isError: true))
    }

    private func resume(with result: JSONValue) async throws -> EngineOutcome {
        let results = pendingResults + [result]
        pendingResults = []
        pendingToolUseId = nil
        messages.append(["role": "user", "content": .array(results)])
        return try await runLoop()
    }

    // MARK: Loop

    private func runLoop() async throws -> EngineOutcome {
        var nudged = false
        for _ in 0..<maxSteps {
            try Task.checkCancellation()
            onEvent(.thinking)
            let response = try await claude.createMessage(requestBody())
            let content = response["content"]?.array ?? []
            let stop = response["stop_reason"]?.string

            if stop == "refusal" {
                throw AnthropicError.refusal(category: response["stop_details"]?["category"]?.string,
                                             explanation: response["stop_details"]?["explanation"]?.string)
            }
            if stop == "max_tokens" { throw AnthropicError.truncated }

            // Echo the assistant turn back verbatim (thinking + fallback blocks included).
            messages.append(["role": "assistant", "content": .array(content)])

            for block in content where block["type"]?.string == "text" {
                if let t = block["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                    onEvent(.note(t))
                }
            }

            let toolUses = content.filter { $0["type"]?.string == "tool_use" }
            if toolUses.isEmpty {
                guard !nudged else { throw EngineError.noDecision }
                nudged = true
                messages.append(["role": "user", "content": [Content.text(
                    "Please finish by calling submit_identification, or ask_user if you need information from me.")]])
                continue
            }

            var results: [JSONValue] = []
            var pause: (id: String, outcome: EngineOutcome)?

            for use in toolUses {
                let id = use["id"]?.string ?? ""
                let name = use["name"]?.string ?? ""
                let input = use["input"] ?? [:]

                switch name {
                case "ask_user", "submit_identification":
                    if pause != nil {
                        results.append(Content.toolResult(id: id, text: "Not run: only one question or submission is handled per turn. Re-issue it if still needed.", isError: true))
                        continue
                    }
                    if name == "ask_user", let q = Self.parseQuestion(input) {
                        pause = (id, .question(q))
                    } else if name == "submit_identification", let ident = Self.parseIdentification(input) {
                        pause = (id, .identified(ident))
                    } else {
                        results.append(Content.toolResult(id: id, text: "Invalid input for \(name); check the schema and retry.", isError: true))
                    }
                default:
                    results.append(await runDiscogsTool(id: id, name: name, input: input))
                }
            }

            if let pause {
                pendingResults = results
                pendingToolUseId = pause.id
                return pause.outcome
            }
            messages.append(["role": "user", "content": .array(results)])
        }
        throw EngineError.tooManySteps
    }

    private func runDiscogsTool(id: String, name: String, input: JSONValue) async -> JSONValue {
        do {
            let output: JSONValue
            switch name {
            case "discogs_search":
                var params: [String: String] = [:]
                for key in ["q", "artist", "release_title", "barcode", "catno", "label", "format", "country", "year", "track"] {
                    if let v = input[key]?.string, !v.isEmpty { params[key] = v }
                    else if let n = input[key]?.int { params[key] = String(n) }
                }
                let page = input["page"]?.int ?? 1
                onEvent(.tool("Searching Discogs: " + params.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", ")))
                output = try await discogs.search(params, page: page)
            case "discogs_get_release":
                guard let rid = input["release_id"]?.int else { throw DiscogsError.http(status: 400, message: "release_id required") }
                onEvent(.tool("Reading release \(rid)"))
                output = try await discogs.releaseForModel(rid)
            case "discogs_master_versions":
                guard let mid = input["master_id"]?.int else { throw DiscogsError.http(status: 400, message: "master_id required") }
                let f = input["format"]?.string, c = input["country"]?.string
                onEvent(.tool("Listing versions of master \(mid)" + [f, c].compactMap { $0 }.map { " · \($0)" }.joined()))
                output = try await discogs.masterVersions(mid, format: f, country: c, page: input["page"]?.int ?? 1)
            default:
                return Content.toolResult(id: id, text: "Unknown tool \(name)", isError: true)
            }
            return Content.toolResult(id: id, text: output.jsonString())
        } catch {
            onEvent(.toolFailed("\(name): \(error.localizedDescription)"))
            return Content.toolResult(id: id, text: "Error: \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: Request

    private func requestBody() -> [String: JSONValue] {
        [
            "max_tokens": 16000,
            "thinking": ["type": "adaptive"],
            "output_config": ["effort": "high"],
            // Automatic prompt caching: the photos are resent every turn, so this matters.
            "cache_control": ["type": "ephemeral"],
            "system": .string(Prompts.system),
            "tools": Prompts.tools,
            "tool_choice": ["type": "auto"],
            "messages": .array(messages),
        ]
    }

    // MARK: Parsing (static for tests)

    static func parseQuestion(_ i: JSONValue) -> FollowUpQuestion? {
        guard let q = i["question"]?.string, !q.isEmpty else { return nil }
        return FollowUpQuestion(question: q,
                                reason: i["reason"]?.string ?? "",
                                suggestedAnswers: i["suggested_answers"]?.stringArray ?? [],
                                wantsPhoto: i["wants_photo"]?.bool ?? false,
                                photoHint: i["photo_hint"]?.string)
    }

    static func parseIdentification(_ i: JSONValue) -> Identification? {
        guard let rid = i["release_id"]?.int, rid > 0 else { return nil }
        let alts = (i["alternatives"]?.array ?? []).compactMap { a -> Identification.Alternative? in
            guard let id = a["release_id"]?.int else { return nil }
            return .init(releaseId: id, reason: a["reason"]?.string ?? "")
        }
        return Identification(releaseId: rid,
                              confidence: Identification.Confidence(rawValue: i["confidence"]?.string ?? "") ?? .low,
                              summary: i["summary"]?.string ?? "",
                              matchedEvidence: i["matched_evidence"]?.stringArray ?? [],
                              unresolved: i["unresolved"]?.stringArray ?? [],
                              alternatives: alts)
    }
}
