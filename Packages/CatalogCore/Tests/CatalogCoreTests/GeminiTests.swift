import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CatalogCore

final class GeminiTests: XCTestCase {
    private let photo = PhotoInput(label: "Front cover", jpeg: Data([0xFF, 0xD8, 0xFF]))
    private let reply = #"""
    {"candidates":[{"content":{"parts":[{"text":"{\"artist\":\"鄭秀文\",\"title\":\"濃情\",\"label\":\"Warner\",\"catalog_numbers\":[\"0630-17219-4\"],\"barcodes\":[],\"matrix_runout\":[],\"country\":\"\",\"year\":\"\",\"format\":\"Cassette\"}"}]},"finishReason":"STOP"}]}
    """#

    func testRequestShapeAndParsing() async throws {
        let t = RecordingTransport([(200, reply)])
        let (facts, cost) = try await GeminiPhotoReader(apiKey: "g", transport: t).read([photo], format: .cassette)
        XCTAssertEqual(facts.artist, "鄭秀文")
        XCTAssertEqual(facts.title, "濃情")
        XCTAssertEqual(facts.catalogNumbers, ["0630-17219-4"])
        XCTAssertEqual(cost, 0)

        let r = t.requests[0]
        XCTAssertEqual(r.url?.absoluteString, "https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-lite-latest:generateContent")
        XCTAssertEqual(r.value(forHTTPHeaderField: "x-goog-api-key"), "g")
        let body = try JSONValue.parse(r.httpBody!)
        let parts = body["contents"]?[0]?["parts"]?.array ?? []
        XCTAssertEqual(parts[1]["inlineData"]?["mimeType"], "image/jpeg")
        XCTAssertEqual(parts[1]["inlineData"]?["data"]?.string, "/9j/")
        XCTAssertTrue(parts.last?["text"]?.string?.contains("Cassette") ?? false)
        XCTAssertEqual(body["generationConfig"]?["responseMimeType"], "application/json")
    }

    func testFallsBackWhenTheAliasIsMissing() async throws {
        let t = RecordingTransport([(404, #"{"error":{"message":"not found"}}"#), (200, reply)])
        _ = try await GeminiPhotoReader(apiKey: "g", transport: t).read([photo], format: .auto)
        XCTAssertTrue(t.requests[1].url!.absoluteString.contains("gemini-2.5-flash-lite:generateContent"))
    }

    func testFriendlyErrors() async {
        for (status, body, expected) in [
            (429, #"{"error":{"message":"Resource exhausted"}}"#, GeminiError.quota),
            (400, #"{"error":{"message":"API key not valid. Please pass a valid API key."}}"#, .badKey),
        ] {
            do {
                _ = try await GeminiPhotoReader(apiKey: "g", transport: RecordingTransport([(status, body)])).read([photo], format: .auto)
                XCTFail("expected \(expected)")
            } catch let e as GeminiError { XCTAssertEqual(e, expected) } catch { XCTFail("\(error)") }
        }
    }

    func testReadersAreTriedInOrderAndFailuresSkipped() async throws {
        struct Failing: PhotoReading {
            var name: String { "Apple Intelligence" }
            func read(_ photos: [PhotoInput], format: MediaFormat) async throws -> (ItemFacts, Double) { throw GeminiError.quota }
        }
        struct Fixed: PhotoReading {
            var name: String { "Gemini" }
            func read(_ photos: [PhotoInput], format: MediaFormat) async throws -> (ItemFacts, Double) {
                (ItemFacts(artist: "Sammi Cheng", title: "濃情"), 0)
            }
        }
        struct NoResults: DiscogsSearching {
            func searchCandidates(_ params: [String: String]) async throws -> [Candidate] { [] }
            func identifierValues(_ releaseId: Int) async throws -> [String] { [] }
        }
        let id = Identifier(discogs: NoResults(), readers: [Failing(), Fixed()])
        _ = try await id.start(onDevice: Evidence(), photos: [photo])
        let helped = await id.helpedBy
        let artist = await id.evidence.artist
        XCTAssertEqual(helped, ["Gemini"])
        XCTAssertEqual(artist, "Sammi Cheng")
    }
}
