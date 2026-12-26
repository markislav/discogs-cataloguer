import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CatalogCore

private func owned(_ id: Int, _ artist: String, _ title: String, labels: [String] = [], styles: [String] = [],
                   genres: [String] = ["Electronic"], master: Int? = nil, kind: DiscogsItem.Kind = .collection) -> DiscogsItem {
    DiscogsItem(kind: kind, releaseId: id, masterId: master, artist: artist, title: title, year: nil, formats: ["CD"],
                catnos: [], thumb: nil, labels: labels, genres: genres, styles: styles)
}

final class TasteTests: XCTestCase {
    let items: [DiscogsItem] = [
        owned(1, "Portishead", "Dummy", labels: ["Go! Beat"], styles: ["Trip Hop"], master: 10),
        owned(2, "Portishead", "Portishead", labels: ["Go! Beat"], styles: ["Trip Hop"]),
        owned(3, "Massive Attack", "Mezzanine", labels: ["Virgin"], styles: ["Trip Hop", "Downtempo"]),
        owned(4, "Boards Of Canada", "Geogaddi", labels: ["Warp Records"], styles: ["IDM", "Downtempo"]),
        owned(5, "Aphex Twin", "Drukqs", labels: ["Warp Records"], styles: ["IDM"]),
        owned(6, "Autechre", "Amber", labels: ["Warp Records"], styles: ["IDM"]),
        owned(7, "Slowdive", "Souvlaki", labels: ["Creation Records"], styles: ["Shoegaze"], genres: ["Rock"]),
        owned(8, "Low", "Things We Lost In The Fire", styles: ["Slowcore"], genres: ["Rock"]),
        owned(9, "Mazzy Star", "So Tonight That I Might See", styles: ["Dream Pop"], genres: ["Rock"], kind: .wantlist),
    ]

    func testProfile() {
        let p = TasteProfile(items)
        XCTAssertEqual(p.collectionSize, 8)
        XCTAssertEqual(p.topArtists.first, .init(name: "Portishead", count: 2))
        XCTAssertEqual(p.topLabels.first, .init(name: "Warp Records", count: 3))
        XCTAssertFalse(p.topLabels.contains { $0.name == "Virgin" }, "major labels ignored")
        XCTAssertEqual(p.knownArtist(in: "PORTISHEAD  ROSELAND NYC LIVE")?.owned, 2)
        XCTAssertNil(p.knownArtist(in: "LOW END THEORY"), "short artist names don't match stray words")
        XCTAssertEqual(p.knownArtist(in: "mazzy star among my swan")?.wanted, 1)
        XCTAssertTrue(p.summary().contains("IDM"))
    }

    func testScoring() {
        let p = TasteProfile(items)
        var byArtist = ShelfFinding(id: 1, spineText: "Portishead Roseland NYC Live")
        Recommender.score(&byArtist, profile: p)
        XCTAssertFalse(byArtist.isWorthALook, "no release found: not a pick")
        XCTAssertTrue(byArtist.isArtistHint)
        XCTAssertEqual(byArtist.reasons.first, "You have 2 releases by Portishead")

        var byTaste = ShelfFinding(id: 2, spineText: "Plaid Not For Threes")
        byTaste.release = Candidate(id: 50, title: "Plaid - Not For Threes", country: "UK", year: "1997", formats: ["CD"],
                                    labels: ["Warp Records"], catnos: ["WARPCD52"], identifiers: [])
            .withDetails(genres: ["Electronic"], styles: ["IDM", "Ambient"], have: 2000, want: 900)
        Recommender.score(&byTaste, profile: p)
        XCTAssertTrue(byTaste.isWorthALook, "\(byTaste)")
        XCTAssertTrue(byTaste.reasons.contains("You have 3 releases on Warp Records"))
        XCTAssertTrue(byTaste.reasons.contains { $0.hasPrefix("Your taste: IDM") })
        XCTAssertFalse(byTaste.collectible)

        var stranger = ShelfFinding(id: 3, spineText: "Michael Bolton Soul Provider")
        stranger.release = Candidate(id: 60, title: "Michael Bolton - Soul Provider", country: "US", year: "1989", formats: ["CD"],
                                     labels: ["Columbia"], catnos: [], identifiers: [])
            .withDetails(genres: ["Rock", "Pop"], styles: ["Soft Rock"], have: 5000, want: 50)
        Recommender.score(&stranger, profile: p)
        XCTAssertFalse(stranger.isWorthALook, "\(stranger)")

        var rare = ShelfFinding(id: 4, spineText: "Some Rarity")
        rare.release = Candidate(id: 70, title: "X - Some Rarity", country: "", year: "", formats: [], labels: [], catnos: [], identifiers: [])
            .withDetails(genres: [], styles: [], have: 300, want: 1200)
        Recommender.score(&rare, profile: p)
        XCTAssertTrue(rare.collectible)
    }

    func testPlausibleSearchHit() {
        let c = Candidate(id: 1, title: "Plaid - Not For Threes", country: "", year: "", formats: [], labels: [], catnos: [], identifiers: [])
        XCTAssertTrue(Recommender.plausible(c, for: "PLAID NOT FOR THREES"))
        XCTAssertFalse(Recommender.plausible(c, for: "PLAID"), "too little matched")
        XCTAssertFalse(Recommender.plausible(c, for: "NOW 44 VARIOUS ARTISTS"))
    }

    func testAdvisorLooksUpAndFlagsOwnedAlbum() async {
        let search = StubSearch([:])
        let hit = Candidate(id: 99, title: "Portishead - Dummy", country: "Europe", year: "1994", formats: ["CD"],
                            labels: ["Go! Beat"], catnos: [], identifiers: []).withMaster(10)
        search.byKey["per_page=5&q=PORTISHEAD DUMMY DIGIPAK"] = [hit]
        let advisor = ShelfAdvisor(discogs: search, index: LibraryIndex(items), profile: TasteProfile(items))
        let spines = [SpineResult(id: 0, text: "PORTISHEAD DUMMY DIGIPAK", matches: []),
                      SpineResult(id: 1, text: "Owned thing", matches: [items[0]]),
                      SpineResult(id: 2, text: "xq", matches: [])]
        let updates = UpdateCounter()
        let findings = await advisor.advise(spines) { _ in updates.bump() }
        XCTAssertEqual(findings.map(\.id), [0, 2], "only spines not already matched")
        XCTAssertEqual(findings[0].release?.id, 99)
        XCTAssertEqual(findings[0].ownership, .ownAlbum([items[0]]), "lookup reveals another pressing of an owned album")
        XCTAssertFalse(findings[1].lookedUp, "too little text to look up")
        XCTAssertEqual(search.queries.count, 1)
        XCTAssertEqual(updates.count, 2)
    }

    func testOldCacheDecodes() throws {
        let json = #"[{"kind":"collection","releaseId":1,"artist":"A","title":"T","formats":["CD"],"catnos":[]}]"#
        let decoded = try JSONDecoder().decode([DiscogsItem].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.first?.styles, [])
    }
}

final class UpdateCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func bump() { lock.lock(); n += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return n }
}

final class TastePickerTests: XCTestCase {
    func testPickRequestIsTextOnlyAndFiltersIds() async throws {
        let reply = #"{"content":[{"type":"text","text":"{\"picks\":[{\"spine_id\":3,\"reason\":\"Trip hop like your Portishead\"},{\"spine_id\":42,\"reason\":\"invented\"}]}"}],"stop_reason":"end_turn","usage":{"input_tokens":1500,"output_tokens":120}}"#
        let t = RecordingTransport([(200, reply)])
        let picker = ClaudeTastePicker(client: AnthropicClient(apiKey: "k", transport: t))
        let profile = TasteProfile([DiscogsItem(kind: .collection, releaseId: 1, masterId: nil, artist: "Portishead", title: "Dummy",
                                                year: nil, formats: [], catnos: [], thumb: nil, styles: ["Trip Hop"])])
        let (picks, cost) = try await picker.pick(profile: profile, spines: [(3, "LAMB FEAR OF FOURS"), (4, "NOW 44")])
        XCTAssertEqual(picks, [.init(spineId: 3, reason: "Trip hop like your Portishead")], "ids not on the shelf are dropped")
        XCTAssertEqual(cost, (1500 * 0.10 + 120 * 0.50) / 1_000_000, accuracy: 1e-12)
        let body = try JSONValue.parse(t.requests[0].httpBody!)
        XCTAssertEqual(body["model"], "claude-haiku-5-5")
        let content = body["messages"]?[0]?["content"]?.array ?? []
        XCTAssertTrue(content.allSatisfy { $0["type"] == "text" }, "no images sent")
        XCTAssertTrue(content[0]["text"]?.string?.contains("3: LAMB FEAR OF FOURS") == true)
    }
}

final class MajorLabelTests: XCTestCase {
    func testRegionalArmsOfMajorsAreMajors() {
        XCTAssertTrue(TasteProfile.isMajor("Warner Music Australia"))
        XCTAssertTrue(TasteProfile.isMajor("Sony Music Entertainment Australia Pty Ltd"))
        XCTAssertTrue(TasteProfile.isMajor("EMI Music Australia"))
        XCTAssertFalse(TasteProfile.isMajor("Mushroom"))
        XCTAssertFalse(TasteProfile.isMajor("Hopeless Records"))
        XCTAssertFalse(TasteProfile.isMajor("Big Brother"))
    }
}

final class CorrectedRowTests: XCTestCase {
    /// A listing photo: the art was read as Bowie's Low, but it was Scary Monsters, which she owns.
    func testChoosingTheRightRecordRechecksOwnership() {
        let mine = owned(1, "David Bowie", "Scary Monsters (And Super Creeps)", genres: ["Rock"], master: 500)
        let index = LibraryIndex([mine])
        let profile = TasteProfile([mine])
        var low = ShelfFinding(id: 7, spineText: "David Bowie Low")
        low.release = Candidate(id: 90, title: "David Bowie - Low", country: "UK", year: "1977", formats: ["Vinyl"],
                                labels: ["RCA"], catnos: [], identifiers: [])
        low.score = 40; low.reasons = ["You have 7 releases by David Bowie"]
        var scary = Candidate(id: 91, title: "David Bowie - Scary Monsters (And Super Creeps)", country: "UK", year: "1980",
                              formats: ["Vinyl"], labels: ["RCA"], catnos: [], identifiers: [])
        scary.masterId = 500
        let fixed = Recommender.corrected(low, to: scary, index: index, profile: profile)
        XCTAssertEqual(fixed.id, 7)
        XCTAssertEqual(fixed.release?.id, 91)
        XCTAssertEqual(fixed.pressingConfirmed, false)
        guard case .ownAlbum = fixed.ownership else { return XCTFail("\(fixed.ownership)") }
        XCTAssertFalse(fixed.isWorthALook)
    }
}
