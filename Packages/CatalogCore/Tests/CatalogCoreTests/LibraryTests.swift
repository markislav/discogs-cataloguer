import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CatalogCore

func item(_ id: Int, _ artist: String, _ title: String, master: Int? = nil, kind: DiscogsItem.Kind = .collection,
          formats: [String] = ["CD", "Album"], catnos: [String] = []) -> DiscogsItem {
    DiscogsItem(kind: kind, releaseId: id, masterId: master, artist: artist, title: title, year: nil,
                formats: formats, catnos: catnos, thumb: nil)
}

final class LibraryTests: XCTestCase {
    let index = LibraryIndex([
        item(1, "Radiohead", "OK Computer", master: 100),
        item(2, "Portishead", "Dummy", master: 200, formats: ["Vinyl", "LP"]),
        item(3, "Björk", "Homogenic", master: 300),
        item(4, "Various", "Now That's What I Call Music! 44", catnos: ["CDNOW 44"]),
        item(5, "Massive Attack", "Mezzanine", master: 500, kind: .wantlist),
        item(6, "Queen", "Greatest Hits", master: 600),
        item(7, "Weezer (2)", "Weezer", master: 700),
    ])

    func testSpineMatchesArtistAndTitle() {
        XCTAssertEqual(index.match(text: "RADIOHEAD  OK COMPUTER").map(\.releaseId), [1])
        XCTAssertEqual(index.match(text: "bjork homogenic").map(\.releaseId), [3], "diacritics folded")
        XCTAssertEqual(index.match(text: "PORTISHEAD DUMMV").map(\.releaseId), [2], "one OCR error tolerated when the artist matches")
        XCTAssertEqual(index.match(text: "Portishead Dummy").map(\.releaseId), [2])
        XCTAssertEqual(index.match(text: "Weezer").map(\.releaseId), [7], "self-titled")
    }

    func testOCRErrorTolerated() {
        XCTAssertEqual(index.match(text: "RADI0HEAD OK COMPUTER").map(\.releaseId), [1])
        XCTAssertEqual(index.match(text: "Massive Attack Mezzanlne").first?.kind, .wantlist)
    }

    func testGenericTitleNeedsArtist() {
        XCTAssertTrue(index.match(text: "ABBA Greatest Hits").isEmpty, "Queen's Greatest Hits must not match ABBA")
        XCTAssertEqual(index.match(text: "QUEEN GREATEST HITS").map(\.releaseId), [6])
        XCTAssertTrue(index.match(text: "Computer World").isEmpty)
        XCTAssertTrue(index.match(text: "Dummy").isEmpty, "one-word title alone is too weak")
    }

    func testCatnoMatchAndVarious() {
        XCTAssertEqual(index.match(text: "cdnow44 2CD").map(\.releaseId), [4])
    }

    func testBarcodeOwnership() {
        func cand(_ id: Int, master: Int?) -> Candidate {
            Candidate(id: id, title: "", country: "", year: "", formats: [], labels: [], catnos: [], identifiers: []).withMaster(master)
        }
        XCTAssertEqual(index.ownership(of: [cand(1, master: 100)]), .ownExact([index.items[0]]))
        XCTAssertEqual(index.ownership(of: [cand(99, master: 200)]), .ownAlbum([index.items[1]]))
        XCTAssertEqual(index.ownership(of: [cand(98, master: 500)]), .wanted([index.items[4]]))
        XCTAssertEqual(index.ownership(of: [cand(97, master: 999)]), .notOwned)
        XCTAssertEqual(index.ownership(of: [cand(97, master: nil), cand(1, master: 100)]), .ownExact([index.items[0]]))
    }

    func testSpineGroupingAndDedup() {
        // Two spines in a lying-down stack; the first has artist and title as separate text boxes.
        let upright = [
            TextLine(text: "OK COMPUTER", midX: 0.7, midY: 0.30, height: 0.03),
            TextLine(text: "RADIOHEAD", midX: 0.2, midY: 0.31, height: 0.03),
            TextLine(text: "Some Band I Don't Own", midX: 0.4, midY: 0.40, height: 0.03),
        ]
        let rotated = [TextLine(text: "Radiohead OK Computer", midX: 0.5, midY: 0.31, height: 0.03)]   // same CD read again
        let results = index.checkSpines([upright, rotated])
        XCTAssertEqual(results.map(\.text), ["RADIOHEAD OK COMPUTER", "Some Band I Don't Own"])
        XCTAssertEqual(results[0].owned.map(\.releaseId), [1])
        XCTAssertTrue(results[1].matches.isEmpty)
    }

    func testLibrarySyncPaginates() async throws {
        let t = RecordingTransport([
            (200, #"{"pagination":{"pages":2,"items":2},"releases":[{"id":1,"basic_information":{"id":1,"master_id":10,"title":"A","year":1990,"artists":[{"name":"X (2)"}],"formats":[{"name":"CD","descriptions":["Album"]}],"labels":[{"name":"L","catno":"L-1"}]}}]}"#),
            (200, #"{"pagination":{"pages":2,"items":2},"releases":[{"id":2,"basic_information":{"id":2,"master_id":0,"title":"B","year":0,"artists":[],"formats":[],"labels":[{"name":"L","catno":"none"}]}}]}"#),
            (200, #"{"pagination":{"pages":1,"items":1},"wants":[{"id":3,"basic_information":{"id":3,"title":"C","artists":[{"name":"Y"}],"formats":[{"name":"Vinyl"}]}}]}"#),
        ])
        let lib = try await DiscogsClient(token: "t", transport: t).library(username: "me")
        XCTAssertEqual(lib.items.map(\.releaseId), [1, 2, 3])
        XCTAssertEqual(lib.items[0].formats, ["CD", "Album"])
        XCTAssertEqual(lib.items[0].masterId, 10)
        XCTAssertNil(lib.items[1].masterId)
        XCTAssertEqual(lib.items[1].catnos, [])
        XCTAssertEqual(lib.items[2].kind, .wantlist)
        XCTAssertTrue(t.requests[0].url!.absoluteString.contains("/collection/folders/0/releases"))
        XCTAssertTrue(t.requests[2].url!.path.hasSuffix("/users/me/wants"))
    }
}

final class RecentCoversTests: XCTestCase {
    func testNewestCollectionCoversFirst() {
        func cover(_ id: Int, _ added: String?, kind: DiscogsItem.Kind = .collection, thumb: String? = "https://i.example/x.jpg") -> DiscogsItem {
            DiscogsItem(kind: kind, releaseId: id, masterId: nil, artist: "A", title: "T", year: nil,
                        formats: ["CD"], catnos: [], thumb: thumb, added: added)
        }
        let lib = Library(items: [
            cover(1, "2024-01-05T10:00:00-08:00"),
            cover(2, "2025-11-20T10:00:00-08:00"),
            cover(3, "2025-12-01T10:00:00-08:00", kind: .wantlist),
            cover(4, "2025-06-01T10:00:00-08:00", thumb: nil),
            cover(2, "2025-11-20T10:00:00-08:00"),   // second copy of the same release
        ])
        XCTAssertEqual(lib.recentCovers().map(\.releaseId), [2, 1])
    }
}
