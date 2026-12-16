import XCTest
@testable import CatalogCore

final class CoverTextTests: XCTestCase {
    func soulDeep(_ id: Int, country: String) -> Candidate {
        Candidate(id: id, title: "Jimmy Barnes - Soul Deep", country: country, year: "1991", formats: ["CD", "Album"],
                  labels: ["Mushroom"], catnos: ["TVD93344"], identifiers: [])
    }

    func testFrontCoverOnlyFindsTheReleaseFromCoverText() async throws {
        let ocr = "Jimmy\nBarnes\nSoul Deep\nSTEREO\n80"
        XCTAssertEqual(CoverText.queries(ocr).first, "jimmy barnes soul deep")
        let unrelated = Candidate(id: 9, title: "Soul Deep - Various", country: "US", year: "2001", formats: ["CD"],
                                  labels: [], catnos: [], identifiers: [])
        let search = StubSearch(["q=jimmy barnes soul deep": [soulDeep(1, country: "Australia"), soulDeep(2, country: "UK"), unrelated]])
        let id = Identifier(discogs: search, reader: nil)
        let step = try await id.start(onDevice: Evidence(ocrText: ocr), photos: [])
        guard case .candidates(let ranked, _, _) = step else { return XCTFail("\(step)") }
        XCTAssertEqual(Set(ranked.map(\.id)), [1, 2], "a result the cover doesn't back up is dropped")
        XCTAssertTrue(ranked[0].reasons.contains("Artist and title on the cover"))
    }

    func testCatalogueNumberOnTheCoverIsTriedFirst() async throws {
        let ocr = "Jimmy Barnes\nSoul Deep\nTVD93344"
        XCTAssertEqual(CoverText.catnoGuesses(ocr), ["TVD93344"])
        let search = StubSearch(["catno=TVD93344": [soulDeep(1, country: "Australia")]])
        let id = Identifier(discogs: search, reader: nil)
        let step = try await id.start(onDevice: Evidence(ocrText: ocr), photos: [])
        guard case .candidates(let ranked, _, _) = step else { return XCTFail("\(step)") }
        XCTAssertEqual(ranked.first?.id, 1)
        XCTAssertEqual(search.queries.first, ["catno": "TVD93344"])
    }

    func testFormIsPrefilledFromTheCover() {
        let g = CoverText.formGuess("Jimmy Barnes\nSoul Deep\nSTEREO\n12:40\nTVD93344")
        XCTAssertEqual(g.artist, "Jimmy Barnes")
        XCTAssertEqual(g.title, "Soul Deep")
        XCTAssertEqual(g.catno, "TVD93344")
    }
}
