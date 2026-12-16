import XCTest
@testable import CatalogCore

/// Cases from a real shelf photo.
final class ShelfReadTests: XCTestCase {
    func c(_ id: Int, _ title: String) -> Candidate {
        Candidate(id: id, title: title, country: "", year: "", formats: ["CD"], labels: [], catnos: [], identifiers: [])
    }

    func testArtistOnlySpineDoesNotPickAnAlbum() {
        XCTAssertFalse(Recommender.plausible(c(1, "Alice Cooper (2) - The Alice Cooper Show"), for: "ALICE COOPER"))
        XCTAssertTrue(Recommender.plausible(c(2, "Anastacia - Anastacia"), for: "ANASTACIA"))
        XCTAssertTrue(Recommender.plausible(c(3, "AC/DC - Black Ice"), for: "88697392382 AC/DC 4 BLACK ICE"))
        XCTAssertTrue(Recommender.plausible(c(4, "Alanis Morissette - Supposed Former Infatuation Junkie"),
                                            for: "Alanis Morissette Supposed For:"))
        XCTAssertTrue(Recommender.plausible(c(5, "The Pretenders - Greatest Hits"),
                                            for: "warner.esp) THE PRETENDERS GREATEST HITERD THE PRETENDERS GREATEST HITODS 8573846072"))
        XCTAssertFalse(Recommender.plausible(c(6, "Cyndi Lauper - She's So Unusual"), for: "CYNDI LAUPER GREATEST HITS"))
    }

    func testLookupQueriesDropJunkAndTruncation() {
        let q = Recommender.lookupQueries("warner.esp) THE PRETENDERS GREATEST HITERD THE PRETENDERS GREATEST HITODS 8573846072 857384607ÍíŘ")
        XCTAssertEqual(q.first, "THE PRETENDERS GREATEST HITERD HITODS")
        XCTAssertTrue(q.contains("THE PRETENDERS GREATEST"))
        XCTAssertEqual(Recommender.lookupQueries("Alanis Morissette Supposed For:")[1], "Alanis Morissette Supposed")
    }

    func testMisreadDigitCatalogueNumberMatchesLibrary() {
        let index = LibraryIndex([item(1, "Alanis Morissette", "Jagged Little Pill", catnos: ["9362-45901-2"])])
        XCTAssertEqual(index.match(text: "936245901ZîšŚ").map(\.releaseId), [1])
        XCTAssertTrue(index.match(text: "5134712000š").isEmpty)
    }

    func testCutShortDuplicateSpineIsDropped() async {
        let advisor = ShelfAdvisor(discogs: StubSearch([:]), index: LibraryIndex([]), profile: TasteProfile([]))
        let spines = [SpineResult(id: 0, text: "Alanis Morissette Supposed For:", matches: []),
                      SpineResult(id: 1, text: "Alanis Morissette Suppo", matches: [])]
        let found = await advisor.advise(spines) { _ in }
        XCTAssertEqual(found.map(\.spineText), ["Alanis Morissette Supposed For:"])
    }
}
