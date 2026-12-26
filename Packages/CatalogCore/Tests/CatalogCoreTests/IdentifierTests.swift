import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CatalogCore

func cand(_ id: Int, country: String, year: String = "1979", catno: String = "SHDW 411", label: String = "Harvest",
          formats: [String] = ["Vinyl", "LP"], ids: [String] = []) -> Candidate {
    Candidate(id: id, title: "Pink Floyd - The Wall", country: country, year: year, formats: formats,
              labels: [label], catnos: [catno], identifiers: ids)
}

final class StubSearch: DiscogsSearching, @unchecked Sendable {
    var byKey: [String: [Candidate]]
    var details: [Int: [String]] = [:]
    var queries: [[String: String]] = []
    init(_ byKey: [String: [Candidate]]) { self.byKey = byKey }
    func searchCandidates(_ params: [String: String]) async throws -> [Candidate] {
        queries.append(params)
        let key = params.keys.sorted().map { "\($0)=\(params[$0]!)" }.joined(separator: "&")
        return byKey[key] ?? []
    }
    func identifierValues(_ releaseId: Int) async throws -> [String] { details[releaseId] ?? [] }
}

final class StubReader: PhotoReading, @unchecked Sendable {
    var calls = 0
    let facts: ItemFacts
    init(_ f: ItemFacts) { facts = f }
    func read(_ photos: [PhotoInput], format: MediaFormat) async throws -> (ItemFacts, Double) {
        calls += 1
        return (facts, 0.0012)
    }
}

let photo = PhotoInput(label: "Front", jpeg: Data([1]))

final class IdentifierTests: XCTestCase {
    func testUniqueBarcodeIsFreeAndConfident() async throws {
        let search = StubSearch(["barcode=5099902987620": [cand(1, country: "UK", ids: ["5 099902 987620"])]])
        let reader = StubReader(ItemFacts())
        let id = Identifier(discogs: search, reader: reader)
        let step = try await id.start(onDevice: Evidence(barcodes: ["5099902987620"]), photos: [photo])
        guard case .candidates(let ranked, let confident, _) = step else { return XCTFail() }
        XCTAssertTrue(confident)
        XCTAssertEqual(ranked.first?.id, 1)
        XCTAssertEqual(reader.calls, 0, "no AI call when the free pass is confident")
        let cost = await id.aiCost
        XCTAssertEqual(cost, 0)
    }

    func testSharedBarcodeAsksCountryThenResolves() async throws {
        let code = "5099902987620"
        let search = StubSearch(["barcode=\(code)": [
            cand(1, country: "UK", ids: [code]), cand(2, country: "Germany", ids: [code]), cand(3, country: "UK", catno: "SHDW 411 X", ids: [code]),
        ]])
        let id = Identifier(discogs: search, reader: nil)
        let step = try await id.start(onDevice: Evidence(barcodes: [code]), photos: [])
        guard case .candidates(_, false, let q?) = step, case .choose(let attr, let opts) = q.kind else { return XCTFail("\(step)") }
        // country splits 2 ways, catno 2 ways: country listed first, ties broken by order
        XCTAssertEqual(attr, .country)
        XCTAssertEqual(Set(opts), ["UK", "Germany"])

        let step2 = try await id.answer(.country, value: "UK")
        guard case .candidates(let ranked2, false, let q2?) = step2, case .choose(.catno, _) = q2.kind else { return XCTFail("\(step2)") }
        XCTAssertEqual(Set(ranked2.prefix(2).map(\.id)), [1, 3])

        let step3 = try await id.answer(.catno, value: "SHDW 411 X")
        guard case .candidates(let ranked3, true, nil) = step3 else { return XCTFail("\(step3)") }
        XCTAssertEqual(ranked3.first?.id, 3)
    }

    func testAIUsedOnlyWhenNeededAndRunoutDecides() async throws {
        let search = StubSearch([
            "catno=SHDW 411&label=Harvest": [cand(1, country: "UK"), cand(2, country: "UK")],
        ])
        search.details = [1: ["SHDW 411 A-3U"], 2: ["SHDW 411 A-2U"]]
        let reader = StubReader(ItemFacts(artist: "Pink Floyd", title: "The Wall", label: "Harvest", catalogNumbers: ["SHDW 411"]))
        let id = Identifier(discogs: search, reader: reader)

        let step = try await id.start(onDevice: Evidence(format: .vinyl), photos: [photo])
        XCTAssertEqual(reader.calls, 1)
        let cost = await id.aiCost
        XCTAssertEqual(cost, 0.0012, accuracy: 1e-9)
        // identical country/catno/label/year and no runout data yet -> nothing to ask except pick
        guard case .candidates(_, false, _) = step else { return XCTFail("\(step)") }

        let step2 = try await id.answerRunout("shdw 411 a-3u")
        guard case .candidates(let ranked, true, nil) = step2 else { return XCTFail("\(step2)") }
        XCTAssertEqual(ranked.first?.id, 1)
    }

    func testNothingFoundAsksForDetails() async throws {
        let tago = Candidate(id: 9, title: "Can - Tago Mago", country: "Germany", year: "1971", formats: ["Vinyl", "LP"],
                             labels: ["United Artists Records"], catnos: ["UAS 29 211"], identifiers: [])
        let search = StubSearch(["artist=Can&release_title=Tago Mago": [tago]])
        let id = Identifier(discogs: search, reader: nil)
        let step = try await id.start(onDevice: Evidence(), photos: [])
        XCTAssertEqual(step, .needDetails)
        let step2 = try await id.addDetails(ItemFacts(artist: "Can", title: "Tago Mago"))
        guard case .candidates(let r, _, _) = step2 else { return XCTFail() }
        XCTAssertEqual(r.first?.id, 9)
    }
}

final class MatcherTests: XCTestCase {
    func testFormatMismatchPenalised() {
        var e = Evidence(format: .cd)
        e.catnos = ["SHDW 411"]
        let r = Matcher.rank([cand(1, country: "UK"), cand(2, country: "UK", formats: ["CD", "Album"])], evidence: e)
        XCTAssertEqual(r.first?.id, 2)
    }

    func testCatnoFoundInPhoneText() {
        let e = Evidence(ocrText: "HARVEST\nSHDW-411\nMade in England")
        let r = Matcher.rank([cand(1, country: "UK"), cand(2, country: "UK", catno: "ABC 1")], evidence: e)
        XCTAssertEqual(r.first?.id, 1)
        XCTAssertTrue(r.first!.reasons.contains("Catalogue number found in photo text"))
    }

    func testReaderParsingAndCost() throws {
        let response: JSONValue = ["usage": ["input_tokens": 6000, "output_tokens": 400]]
        XCTAssertEqual(ClaudePhotoReader.cost(response, model: "claude-haiku-5-5"), 0.0008, accuracy: 1e-9)
        let f = ClaudePhotoReader.facts(["artist": "Can", "title": "Ege Bamyasi", "label": "", "catalog_numbers": ["UAS 29 414"],
                                         "barcodes": [], "matrix_runout": [], "country": "Germany", "year": "", "format": "Vinyl"])
        var e = Evidence()
        e.merge(f)
        XCTAssertEqual(e.artist, "Can")
        XCTAssertNil(e.label)
        XCTAssertEqual(e.format, .vinyl)
        XCTAssertEqual(e.country, "Germany")
    }
}

final class IdentifierTextSearchTests: XCTestCase {
    private func golden(_ id: Int, _ title: String) -> Candidate {
        Candidate(id: id, title: title, country: "Korea", year: "2023", formats: ["CD", "Album"],
                  labels: ["Big Hit Music"], catnos: [""], identifiers: [])
    }

    /// The cover said GOLDEN by Jung Kook; Discogs' keyword search offered BTS - Proof.
    func testKeywordHitThatDoesNotFitIsDropped() async throws {
        let search = StubSearch(["q=Jung Kook Golden": [golden(1, "BTS - Proof")]])
        let id = Identifier(discogs: search, reader: nil)
        let step = try await id.addDetails(ItemFacts(artist: "Jung Kook", title: "Golden"))
        guard case .needDetails = step else { return XCTFail("a wrong album was offered: \(step)") }
    }

    func testKeywordHitThatFitsIsKept() async throws {
        let search = StubSearch(["q=Jung Kook Golden": [golden(1, "BTS - Proof"), golden(2, "Jung Kook - Golden")]])
        let id = Identifier(discogs: search, reader: nil)
        let step = try await id.addDetails(ItemFacts(artist: "Jung Kook", title: "Golden"))
        guard case .candidates(let ranked, _, _) = step else { return XCTFail("\(step)") }
        XCTAssertEqual(ranked.map(\.id), [2])
    }

    func testArtistOnlySearchKeepsThatArtist() {
        var e = Evidence(); e.artist = "Sammi"
        XCTAssertTrue(Identifier.fits(golden(1, "Sammi Cheng - Ten Thousand Love"), e))
        XCTAssertFalse(Identifier.fits(golden(2, "Faye Wong - Sky"), e))
    }
}

final class PressingDifferenceTests: XCTestCase {
    private func ver(_ id: Int, _ extra: [String], country: String = "South Korea") -> Candidate {
        Candidate(id: id, title: "BOYNEXTDOOR - Why..", country: country, year: "2023", formats: ["CD", "EP"] + extra,
                  labels: ["KOZ Entertainment"], catnos: ["KOZ0294"], identifiers: [])
    }

    func testVersionsShowWhatSetsThemApart() {
        let d = Candidate.differences([ver(1, ["Moody Ver."]), ver(2, ["Sticky Ver."]), ver(3, ["Weverse Albums Ver."])])
        XCTAssertEqual(d[1], "Moody Ver.")
        XCTAssertEqual(d[3], "Weverse Albums Ver.")
    }

    func testCountryCountsAsADifference() {
        let d = Candidate.differences([ver(1, []), ver(2, [], country: "Japan")])
        XCTAssertEqual(d[2], "Japan")
    }

    func testTrueTwinsHaveNothingToShow() {
        let d = Candidate.differences([ver(1, []), ver(2, [])])
        XCTAssertEqual(d[1], "")
        XCTAssertEqual(d[2], "")
    }
}

final class PressingExtrasTests: XCTestCase {
    func testRowsLeaveOutWhatTheyAlreadyShow() {
        let a = Candidate(id: 1, title: "U2 - War", country: "UK", year: "1983", formats: ["Vinyl", "LP"], labels: ["Island"], catnos: ["ILPS 9733"], identifiers: [])
        let b = Candidate(id: 2, title: "U2 - War", country: "US", year: "1983", formats: ["Vinyl", "LP", "Club Edition"], labels: ["Island"], catnos: ["90067-1"], identifiers: [])
        let d = Candidate.differences([a, b], basics: false)
        XCTAssertEqual(d[1], "")
        XCTAssertEqual(d[2], "Club Edition")
    }
}

final class BareCatnoTests: XCTestCase {
    /// "MFP STEREO 5762": the number alone found Indicate, Dis 'N' Dat, Cindy & Bert, 50 Cent…
    func testBareNumberOnAnotherLabelIsNotOffered() async throws {
        let wrong = Candidate(id: 5, title: "Indicate - Cojeme", country: "Germany", year: "1987", formats: ["Vinyl", "12\""],
                              labels: ["ZYX Records"], catnos: ["5762"], identifiers: [])
        let search = StubSearch(["catno=5762": [wrong]])
        let id = Identifier(discogs: search, reader: nil)
        let step = try await id.addDetails(ItemFacts(title: "Honky Tonk Piano Time", label: "Music For Pleasure", catalogNumbers: ["5762"]))
        guard case .needDetails = step else { return XCTFail("an unrelated record was offered: \(step)") }
        XCTAssertFalse(search.queries.contains(["catno": "5762"]), "the bare number shouldn't be searched on its own")
    }

    func testBareNumberOnTheSameLabelStillCounts() {
        var e = Evidence(); e.catnos = ["5762"]; e.label = "Music For Pleasure"
        let right = Candidate(id: 6, title: "Roger Dene - Honky Tonk Piano Time", country: "Australia", year: "", formats: ["Vinyl"],
                              labels: ["Music For Pleasure"], catnos: ["MFP 5762"], identifiers: [])
        let other = Candidate(id: 7, title: "Indicate - Cojeme", country: "Germany", year: "", formats: ["Vinyl"],
                              labels: ["ZYX Records"], catnos: ["5762"], identifiers: [])
        let ranked = Matcher.rank([right, other], evidence: e)
        XCTAssertFalse(ranked.first { $0.id == 7 }!.reasons.contains("Catalogue number matches"))
    }
}
