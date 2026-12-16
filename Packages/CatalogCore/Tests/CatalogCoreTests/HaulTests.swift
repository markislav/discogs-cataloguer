import XCTest
@testable import CatalogCore

final class HaulTests: XCTestCase {
    func line(_ t: String, _ x: Double, _ y: Double, h: Double = 0.02) -> TextLine { TextLine(text: t, midX: x, midY: y, height: h) }

    func testFlatLayIsSplitIntoItems() {
        let left = Box(x: 0.05, y: 0.55, width: 0.4, height: 0.4)
        let right = Box(x: 0.55, y: 0.55, width: 0.4, height: 0.4)
        let bottom = Box(x: 0.05, y: 0.05, width: 0.9, height: 0.4)       // two items detected as one box
        let booklet = Box(x: 0.1, y: 0.6, width: 0.3, height: 0.3)        // inside `left`
        let blank = Box(x: 0.6, y: 0.6, width: 0.1, height: 0.1)          // inside `right`
        let regions = HaulLayout.regions(
            rects: [left, right, bottom, booklet, blank],
            codes: [.init(value: "111", box: Box(x: 0.2, y: 0.7, width: 0.05, height: 0.03)),
                    .init(value: "222", box: Box(x: 0.2, y: 0.2, width: 0.05, height: 0.03)),
                    .init(value: "333", box: Box(x: 0.7, y: 0.2, width: 0.05, height: 0.03)),
                    .init(value: "111", box: Box(x: 0.2, y: 0.7, width: 0.05, height: 0.03))],
            lines: [line("small print", 0.7, 0.9), line("MIDNIGHT OIL", 0.7, 0.8, h: 0.05)])
        XCTAssertEqual(regions.count, 4)
        XCTAssertEqual(regions.map(\.barcodes), [["111"], [], ["222"], ["333"]])
        XCTAssertEqual(regions[1].text, "MIDNIGHT OIL\nsmall print", "biggest text first")
    }

    func testStatuses() async throws {
        func c(_ id: Int, _ country: String, code: String = "5099746000000") -> Candidate {
            Candidate(id: id, title: "Midnight Oil - Diesel And Dust", country: country, year: "1987", formats: ["CD"],
                      labels: [], catnos: [], identifiers: [code])
        }
        let search = StubSearch(["barcode=5099746000000": [c(1, "Australia"), c(2, "Europe")],
                                 "barcode=9300000000000": [c(3, "Australia", code: "9300000000000")]])
        let shared = try await HaulIdentifier.identify(HaulRegion(box: Box(x: 0, y: 0, width: 1, height: 1),
                                                                  barcodes: ["5099746000000"], text: ""), discogs: search)
        guard case .choose(let options) = shared.0 else { return XCTFail("\(shared.0)") }
        XCTAssertEqual(Set(options.map(\.id)), [1, 2])

        let unique = try await HaulIdentifier.identify(HaulRegion(box: Box(x: 0, y: 0, width: 1, height: 1),
                                                                  barcodes: ["9300000000000"], text: ""), discogs: search)
        guard case .identified(let one) = unique.0 else { return XCTFail("\(unique.0)") }
        XCTAssertEqual(one.id, 3)

        let none = try await HaulIdentifier.identify(HaulRegion(box: Box(x: 0, y: 0, width: 1, height: 1),
                                                                barcodes: [], text: "abstract art"), discogs: search)
        XCTAssertEqual(none.0, .notFound)
    }
}
