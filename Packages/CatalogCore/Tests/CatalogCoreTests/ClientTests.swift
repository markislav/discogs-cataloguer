import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CatalogCore

final class RecordingTransport: HTTPTransport, @unchecked Sendable {
    var requests: [URLRequest] = []
    var replies: [(Int, String)]
    init(_ replies: [(Int, String)]) { self.replies = replies }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let (status, body) = replies.removeFirst()
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: [:])!)
    }
}

final class ClientTests: XCTestCase {
    func testAnthropicRequestShape() async throws {
        let t = RecordingTransport([(200, #"{"content":[],"stop_reason":"end_turn"}"#)])
        let c = AnthropicClient(apiKey: "k", model: "claude-opus-5-5", transport: t)
        _ = try await c.createMessage(["max_tokens": 10, "messages": []])
        let r = t.requests[0]
        XCTAssertEqual(r.value(forHTTPHeaderField: "x-api-key"), "k")
        XCTAssertEqual(r.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        let body = try JSONValue.parse(r.httpBody!)
        XCTAssertEqual(body["model"], "claude-opus-5-5")
        XCTAssertEqual(body["fallbacks"], "default", "fallbacks on models that support them")
        XCTAssertEqual(body["max_tokens"]?.int, 10)
        XCTAssertTrue(String(data: r.httpBody!, encoding: .utf8)!.contains(#""max_tokens":10"#), "integers must encode without decimals")
    }

    func testAnthropicErrorSurfaced() async throws {
        let t = RecordingTransport([(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"bad"}}"#)])
        do { _ = try await AnthropicClient(apiKey: "k", transport: t).createMessage([:]); XCTFail() }
        catch let e as AnthropicError { XCTAssertEqual(e, .http(status: 400, type: "invalid_request_error", message: "bad")) }
    }

    func testDiscogsSearchAndAdd() async throws {
        let t = RecordingTransport([
            (200, #"{"pagination":{"items":2},"results":[{"id":1,"master_id":9,"title":"A - B","country":"UK","year":"1979","format":["Vinyl","LP"],"label":["Harvest"],"catno":"SHVL 804","barcode":["123","456"]}]}"#),
            (201, #"{"instance_id":77}"#),
            (404, #"{"message":"not found"}"#),
        ])
        let d = DiscogsClient(token: "tok", transport: t)
        let res = try await d.searchCandidates(["catno": "SHVL 804", "country": ""])
        XCTAssertEqual(res.first?.id, 1)
        XCTAssertEqual(res.first?.identifiers, ["123", "456"])
        XCTAssertEqual(res.first?.catnos, ["SHVL 804"])
        let url = t.requests[0].url!.absoluteString
        XCTAssertTrue(url.contains("catno=SHVL%20804"), url)
        XCTAssertFalse(url.contains("country="), "empty params are dropped")
        XCTAssertEqual(t.requests[0].value(forHTTPHeaderField: "Authorization"), "Discogs token=tok")

        let inst = try await d.addToCollection(username: "me", folderId: 0, releaseId: 1)
        XCTAssertEqual(inst, 77)
        XCTAssertTrue(t.requests[1].url!.path.hasSuffix("/users/me/collection/folders/1/releases/1"), "folder 0 maps to Uncategorized")

        let owned = try await d.ownedCopies(username: "me", releaseId: 1)
        XCTAssertEqual(owned, 0)
    }

    func testReleaseSummary() throws {
        let raw = try JSONValue.parse(Data(#"""
        {"id":249504,"master_id":10362,"title":"The Wall","year":1979,"country":"UK","thumb":"https://i.discogs.com/t.jpg",
         "artists":[{"name":"Pink Floyd"}],"labels":[{"name":"Harvest","catno":"SHDW 411"}],
         "formats":[{"name":"Vinyl","qty":"2","descriptions":["LP","Album"]}],
         "identifiers":[{"type":"Matrix / Runout","description":"Side 1","value":"SHDW 411 A-3U"},{"type":"Barcode","value":"5 099902 987620"}],
         "images":[{"type":"secondary","uri":"https://x/2.jpg"},{"type":"primary","uri":"https://x/1.jpg"}],
         "tracklist":[{"position":"A1","title":"In The Flesh?","duration":"3:19"}],"notes":"Gatefold."}
        """#.utf8))
        let s = DiscogsClient.summary(raw)
        XCTAssertEqual(s.formats, ["2 × Vinyl, LP, Album"])
        XCTAssertEqual(s.labels, ["Harvest – SHDW 411"])
        XCTAssertEqual(s.coverURL?.absoluteString, "https://x/1.jpg")
        XCTAssertEqual(s.identifiers[0], "Matrix / Runout (Side 1): SHDW 411 A-3U")
    }

    func testHaikuSkipsFallbacks() async throws {
        let t = RecordingTransport([(200, #"{"content":[],"stop_reason":"end_turn"}"#)])
        _ = try await AnthropicClient(apiKey: "k", transport: t).createMessage([:])
        let body = try JSONValue.parse(t.requests[0].httpBody!)
        XCTAssertEqual(body["model"], "claude-haiku-5-5")
        XCTAssertNil(body["fallbacks"])
        XCTAssertNil(t.requests[0].value(forHTTPHeaderField: "anthropic-beta"))
    }
}
