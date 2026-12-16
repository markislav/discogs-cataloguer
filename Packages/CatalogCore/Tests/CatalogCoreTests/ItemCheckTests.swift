import XCTest
@testable import CatalogCore

final class ItemCheckTests: XCTestCase {
    let index = LibraryIndex([
        item(1, "Jimmy Barnes", "Soul Deep", master: 100),
        item(2, "Portishead", "Dummy", master: 200, kind: .wantlist),
    ])

    func testOwnedCoverMatchesTheLibraryWithoutDiscogs() async {
        let search = StubSearch([:])
        let v = await ItemCheck.run(barcodes: [], coverText: "Jimmy\nBarnes\nSoul Deep\nSTEREO", index: index, discogs: search)
        XCTAssertEqual(v?.source, .library)
        guard case .ownExact(let items)? = v?.ownership else { return XCTFail("\(String(describing: v))") }
        XCTAssertEqual(items.first?.releaseId, 1)
        XCTAssertTrue(search.queries.isEmpty, "owned items are found offline")
    }

    func testBarcodeOfAnotherPressingSaysSameAlbum() async {
        let c = Candidate(id: 50, title: "Jimmy Barnes - Soul Deep", country: "UK", year: "1991",
                          formats: ["CD"], labels: [], catnos: [], identifiers: ["9325583012345"]).withMaster(100)
        let search = StubSearch(["barcode=9325583012345": [c]])
        let v = await ItemCheck.run(barcodes: ["9325583012345"], coverText: "", index: index, discogs: search)
        XCTAssertEqual(v?.source, .barcode)
        XCTAssertEqual(v?.releaseId, 50)
        guard case .ownAlbum? = v?.ownership else { return XCTFail("\(String(describing: v))") }
    }

    func testUnownedCoverIsLookedUpOnDiscogs() async {
        let c = Candidate(id: 60, title: "Midnight Oil - Diesel And Dust", country: "Australia", year: "1987",
                          formats: ["CD"], labels: [], catnos: [], identifiers: [])
        let search = StubSearch(["q=midnight oil diesel and dust": [c]])
        let v = await ItemCheck.run(barcodes: [], coverText: "MIDNIGHT OIL\nDiesel and Dust", index: index, discogs: search)
        XCTAssertEqual(v?.source, .cover)
        XCTAssertEqual(v?.ownership, .notOwned)
    }

    func testShelfNoiseGivesNoVerdict() async {
        let v = await ItemCheck.run(barcodes: [], coverText: "12:40\nSTEREO\nCD", index: index, discogs: StubSearch([:]))
        XCTAssertNil(v)
    }
}
