import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CatalogCore

/// Returns scripted responses and records each request body.
final class ScriptedClaude: MessageSender, @unchecked Sendable {
    var responses: [JSONValue]
    var requests: [[String: JSONValue]] = []
    init(_ r: [JSONValue]) { responses = r }
    func createMessage(_ body: [String: JSONValue]) async throws -> JSONValue {
        requests.append(body)
        return responses.removeFirst()
    }
}

final class StubDiscogs: DiscogsLookup, @unchecked Sendable {
    var searches: [[String: String]] = []
    func search(_ params: [String: String], page: Int) async throws -> JSONValue {
        searches.append(params)
        return ["results": [["release_id": 111, "country": "UK"], ["release_id": 222, "country": "US"]]]
    }
    func releaseForModel(_ id: Int) async throws -> JSONValue {
        if id == 404 { throw DiscogsError.http(status: 404, message: "Release not found.") }
        return ["release_id": .number(Double(id))]
    }
    func masterVersions(_ masterId: Int, format: String?, country: String?, page: Int) async throws -> JSONValue { ["versions": []] }
}

func toolUse(_ id: String, _ name: String, _ input: JSONValue) -> JSONValue {
    ["type": "tool_use", "id": .string(id), "name": .string(name), "input": input]
}

final class EngineTests: XCTestCase {
    func testSearchAskAnswerSubmit() async throws {
        let thinking: JSONValue = ["type": "thinking", "thinking": "", "signature": "sig123"]
        let claude = ScriptedClaude([
            ["stop_reason": "tool_use", "content": [thinking, ["type": "text", "text": "Checking the barcode."],
                toolUse("t1", "discogs_search", ["barcode": "5099902987620", "format": "Vinyl"]),
                toolUse("t2", "discogs_get_release", ["release_id": 404])]],
            ["stop_reason": "tool_use", "content": [
                toolUse("t3", "discogs_get_release", ["release_id": 111]),
                toolUse("t4", "ask_user", ["question": "Which country is printed on the label?", "reason": "UK and US share the barcode",
                                           "suggested_answers": ["UK", "US"], "wants_photo": false])]],
            ["stop_reason": "tool_use", "content": [
                toolUse("t5", "submit_identification", ["release_id": 111, "confidence": "high", "summary": "UK press",
                    "matched_evidence": ["barcode", "country"], "unresolved": [], "alternatives": [["release_id": 222, "reason": "US press"]]])]],
        ])
        let discogs = StubDiscogs()
        let engine = IdentificationEngine(claude: claude, discogs: discogs)
        let events = EventLog()
        await engine.setEventHandler { events.add($0) }

        let photo = PhotoInput(label: "Front cover", jpeg: Data([0xFF, 0xD8, 0xFF]), barcodes: ["5099902987620"])
        let first = try await engine.start(photos: [photo], format: .vinyl, userNotes: "")
        guard case .question(let q) = first else { return XCTFail("expected question, got \(first)") }
        XCTAssertEqual(q.suggestedAnswers, ["UK", "US"])
        XCTAssertEqual(discogs.searches.first?["barcode"], "5099902987620")

        // The second request must carry results for both tools, with the 404 flagged as an error,
        // and the assistant turn (thinking block included) echoed verbatim.
        let req2 = claude.requests[1]["messages"]!.array!
        XCTAssertEqual(req2[1]["content"]?[0], thinking)
        let results = req2[2]["content"]!.array!
        XCTAssertEqual(results.map { $0["tool_use_id"]!.string! }, ["t1", "t2"])
        XCTAssertEqual(results[1]["is_error"], true)
        XCTAssertEqual(claude.requests[0]["fallbacks"], nil, "fallbacks is added by AnthropicClient, not the engine")
        XCTAssertEqual(claude.requests[0]["thinking"]?["type"], "adaptive")

        let second = try await engine.answer("UK")
        guard case .identified(let ident) = second else { return XCTFail("expected identification") }
        XCTAssertEqual(ident.releaseId, 111)
        XCTAssertEqual(ident.confidence, .high)
        XCTAssertEqual(ident.alternatives.first?.releaseId, 222)

        // The answer turn carries t3's result plus the ask_user answer, in one user message.
        let req3 = claude.requests[2]["messages"]!.array!
        let answerTurn = req3.last!["content"]!.array!
        XCTAssertEqual(answerTurn.map { $0["tool_use_id"]!.string! }, ["t3", "t4"])
        XCTAssertEqual(answerTurn[1]["content"]?[0]?["text"], "UK")

        XCTAssertTrue(events.items.contains { if case .note("Checking the barcode.") = $0 { return true }; return false })
    }

    func testRejectContinuesAndRefusalThrows() async throws {
        let claude = ScriptedClaude([
            ["stop_reason": "tool_use", "content": [toolUse("s1", "submit_identification", ["release_id": 5, "confidence": "low", "summary": "",
                "matched_evidence": [], "unresolved": [], "alternatives": []])]],
            ["stop_reason": "refusal", "content": [], "stop_details": ["type": "refusal", "category": "cyber"]],
        ])
        let engine = IdentificationEngine(claude: claude, discogs: StubDiscogs())
        _ = try await engine.start(photos: [], format: .auto, userNotes: "a note")
        do {
            _ = try await engine.reject(feedback: "It's the Japanese pressing")
            XCTFail("expected refusal")
        } catch let e as AnthropicError {
            XCTAssertEqual(e, .refusal(category: "cyber", explanation: nil))
        }
        let last = claude.requests[1]["messages"]!.array!.last!
        XCTAssertEqual(last["content"]?[0]?["tool_use_id"], "s1")
        XCTAssertEqual(last["content"]?[0]?["is_error"], true)
    }

    func testNudgeThenNoDecision() async throws {
        let claude = ScriptedClaude([
            ["stop_reason": "end_turn", "content": [["type": "text", "text": "Hmm"]]],
            ["stop_reason": "end_turn", "content": [["type": "text", "text": "Still hmm"]]],
        ])
        let engine = IdentificationEngine(claude: claude, discogs: StubDiscogs())
        do { _ = try await engine.start(photos: [], format: .auto, userNotes: ""); XCTFail() }
        catch EngineError.noDecision {}
    }
}

final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _items: [EngineEvent] = []
    func add(_ e: EngineEvent) { lock.lock(); _items.append(e); lock.unlock() }
    var items: [EngineEvent] { lock.lock(); defer { lock.unlock() }; return _items }
}
