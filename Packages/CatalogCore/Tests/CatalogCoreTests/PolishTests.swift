import XCTest
@testable import CatalogCore

final class PolishTests: XCTestCase {
    func testDisplayNamesDropDiscogsNumbers() {
        XCTAssertEqual(DisplayName.clean("Alice Cooper (2)"), "Alice Cooper")
        let c = Candidate(id: 1, title: "Train (2) - Drops Of Jupiter", country: "", year: "", formats: [], labels: [], catnos: [], identifiers: [])
        XCTAssertEqual(c.displayTitle, "Train – Drops Of Jupiter")
    }

    func testUnlinkedReissueStillCountsAsOwned() {
        let index = LibraryIndex([item(1, "Alanis Morissette", "Jagged Little Pill", master: nil)])
        let reissue = Candidate(id: 99, title: "Alanis Morissette - Jagged Little Pill", country: "US", year: "2015",
                                formats: ["Vinyl"], labels: [], catnos: [], identifiers: []).withMaster(12345)
        guard case .ownAlbum(let items) = index.ownership(of: [reissue]) else { return XCTFail() }
        XCTAssertEqual(items.map(\.releaseId), [1])
        let other = Candidate(id: 98, title: "Alanis Morissette - Under Rug Swept", country: "", year: "",
                              formats: [], labels: [], catnos: [], identifiers: [])
        XCTAssertEqual(index.ownership(of: [other]), .notOwned)
    }

    func testFragmentsOfAMatchedSpineAreDropped() {
        let index = LibraryIndex([item(1, "Alanis Morissette", "Jagged Little Pill")])
        let lines = [[TextLine(text: "ALANIS MORISSETTE JAGGED LITTLE PILL", midX: 0.5, midY: 0.8, height: 0.02),
                      TextLine(text: "JAGGED DITTEP", midX: 0.5, midY: 0.3, height: 0.02),
                      TextLine(text: "MIDNIGHT OIL DIESEL AND DUST", midX: 0.5, midY: 0.1, height: 0.02)]]
        let spines = index.checkSpines(lines)
        XCTAssertEqual(Set(spines.map(\.text)), ["ALANIS MORISSETTE JAGGED LITTLE PILL", "MIDNIGHT OIL DIESEL AND DUST"])
    }

    func testRateLimiterAllowsABurstThenPaces() async {
        let limiter = RateLimiter(capacity: 3, perSecond: 10)
        let start = Date()
        for _ in 0..<5 { await limiter.take() }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertGreaterThan(elapsed, 0.15)
        XCTAssertLessThan(elapsed, 1.0)
    }
}

final class SearchTests: XCTestCase {
    let index = LibraryIndex([
        item(1, "Alanis Morissette", "Jagged Little Pill", catnos: ["9362-45901-2"]),
        item(2, "Alice Cooper (2)", "Trash"),
        item(3, "Pink Floyd", "The Wall", kind: .wantlist),
        item(4, "Various", "Alice In Chains Tribute"),
    ])

    func testTypedSearch() {
        XCTAssertEqual(index.search("jag pill").map(\.releaseId), [1])
        XCTAssertEqual(index.search("ali").map(\.releaseId), [2, 4], "artist matches before title matches")
        XCTAssertEqual(index.search("wall").map(\.releaseId), [3])
        XCTAssertEqual(index.search("45901").map(\.releaseId), [1])
        XCTAssertTrue(index.search("   ").isEmpty)
    }
}
