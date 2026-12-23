import XCTest
@testable import CatalogCore

final class VinylColourTests: XCTestCase {
    private func item(_ id: Int, _ formats: [String], kind: DiscogsItem.Kind = .collection, master: Int? = 7) -> DiscogsItem {
        DiscogsItem(kind: kind, releaseId: id, masterId: master, artist: "Noah Kahan", title: "The Great Divide", year: 2025,
                    formats: formats, catnos: [], thumb: nil)
    }

    func testReadsDiscogsColourText() {
        XCTAssertEqual(VinylColour.name(of: ["Vinyl", "LP", "Album", "Limited Edition", "Translucent 'Beer Bottle'"]),
                       "Translucent 'Beer Bottle'")
        XCTAssertTrue(VinylColour.isColoured(["Vinyl", "LP", "Coke Bottle Clear"]))
        XCTAssertTrue(VinylColour.isColoured(["Vinyl", "LP", "Picture Disc"]))
        XCTAssertFalse(VinylColour.isColoured(["Vinyl", "LP", "Album", "Reissue", "180 Gram"]))
        XCTAssertFalse(VinylColour.isColoured(["Vinyl", "LP", "Black"]))
        XCTAssertFalse(VinylColour.isColoured(["CD", "Album", "Mixed"]))
        XCTAssertEqual(VinylColour.describe(["Vinyl", "LP"]), "black")
    }

    func testReadsStickers() {
        XCTAssertEqual(VinylColour.seen("Limited Edition \"Beer Bottle\" Translucent Vinyl"), .named(["beer", "bottle", "translucent"]))
        XCTAssertEqual(VinylColour.seen("The Caudal Blue Vinyl"), .named(["caudal", "blue"]))
        XCTAssertEqual(VinylColour.seen("Limited edition coloured vinyl"), .anyColour)
        XCTAssertEqual(VinylColour.seen("180 gram heavyweight"), VinylColour.Seen.none)
        XCTAssertFalse(VinylColour.isColour(VinylColour.seen("Black vinyl")))
    }

    func testFit() {
        let beer = VinylColour.seen("Translucent 'Beer Bottle' vinyl")
        XCTAssertEqual(VinylColour.fit(beer, ["Vinyl", "LP", "Beer Bottle Translucent"]), 1)
        XCTAssertEqual(VinylColour.fit(beer, ["Vinyl", "LP", "Red"]), 0)
        XCTAssertEqual(VinylColour.fit(beer, ["Vinyl", "LP"]), 0)
        XCTAssertEqual(VinylColour.fit(.anyColour, ["Vinyl", "LP", "Blue Marbled"]), 0.5)
    }

    func testOwnedOnBlackIsNotYouHaveIt() {
        let index = LibraryIndex([item(1, ["Vinyl", "LP", "Album"])])
        let seen = SeenItem(artist: "Noah Kahan", title: "The Great Divide", variant: "Limited edition 'Beer Bottle' translucent vinyl")
        let r = index.checkSeen([seen], ocr: [])
        XCTAssertEqual(r.first?.matches, [], "it's looked up as a pressing she doesn't have")
        XCTAssertEqual(r.first?.ownedInOtherColour?.map(\.releaseId), [1])

        let same = LibraryIndex([item(2, ["Vinyl", "LP", "Album", "Beer Bottle Translucent"])])
        XCTAssertEqual(same.checkSeen([seen], ocr: []).first?.matches.map(\.releaseId), [2], "she has this colour")
        let noSticker = SeenItem(artist: "Noah Kahan", title: "The Great Divide")
        XCTAssertEqual(index.checkSeen([noSticker], ocr: []).first?.matches.map(\.releaseId), [1])
    }

    struct Search: DiscogsSearching {
        let hits: [Candidate]
        let versions: [Candidate]
        func searchCandidates(_ params: [String: String]) async throws -> [Candidate] { hits }
        func identifierValues(_ releaseId: Int) async throws -> [String] { [] }
        func masterVersions(_ masterId: Int, artist: String) async throws -> [Candidate] { versions }
    }
    private func c(_ id: Int, _ formats: [String]) -> Candidate {
        Candidate(id: id, title: "Noah Kahan - The Great Divide", country: "US", year: "2025", formats: formats,
                  labels: [], catnos: [], identifiers: []).withMaster(7)
    }

    func testFindsTheColourPressingAndMakesItAPick() async {
        let owned = item(1, ["Vinyl", "LP", "Album"])
        let index = LibraryIndex([owned])
        let seen = SeenItem(artist: "Noah Kahan", title: "The Great Divide", variant: "'Beer Bottle' translucent vinyl")
        let spines = index.checkSeen([seen], ocr: [])
        let search = Search(hits: [c(1, ["Vinyl", "LP", "Album"])],
                            versions: [c(1, ["Vinyl", "LP", "Album"]), c(5, ["Vinyl", "LP", "Album", "Red"]),
                                       c(9, ["Vinyl", "LP", "Album", "Beer Bottle Translucent"])])
        let f = await ShelfAdvisor(discogs: search, index: index, profile: TasteProfile([owned])).advise(spines) { _ in }
        XCTAssertEqual(f.first?.release?.id, 9)
        XCTAssertEqual(f.first?.ownership, .notOwned)
        XCTAssertEqual(f.first?.pressingConfirmed, true)
        XCTAssertEqual(f.first?.reasons.first, "You have it on black. This one's Beer Bottle Translucent.")
        XCTAssertTrue(f.first?.isWorthALook == true)
    }

    func testNotFoundStaysYouHaveIt() async {
        let owned = item(1, ["Vinyl", "LP", "Album"])
        let index = LibraryIndex([owned])
        let spines = index.checkSeen([SeenItem(artist: "Noah Kahan", title: "The Great Divide", variant: "Blue vinyl")], ocr: [])
        let f = await ShelfAdvisor(discogs: Search(hits: [], versions: []), index: index, profile: TasteProfile([owned])).advise(spines) { _ in }
        XCTAssertEqual(f.first?.ownership, .ownAlbum([owned]))
    }

    func testWantlistColour() {
        let red = item(3, ["Vinyl", "LP", "Red Translucent"], kind: .wantlist)
        XCTAssertEqual(VinylColour.wantNote(seen: VinylColour.seen("Red translucent vinyl"), thisColour: nil, wanted: [red]),
                       "The Red Translucent one you want!")
        XCTAssertEqual(VinylColour.wantNote(seen: VinylColour.seen("Blue vinyl"), thisColour: nil, wanted: [red]),
                       "You want the Red Translucent one. This one isn't.")
        XCTAssertEqual(VinylColour.wantNote(seen: .none, thisColour: nil, wanted: [red]),
                       "You want the Red Translucent one. Check the colour.")
        XCTAssertNil(VinylColour.wantNote(seen: .none, thisColour: nil, wanted: [item(4, ["Vinyl", "LP"], kind: .wantlist)]),
                     "any pressing will do")
    }

    func testTasteCountsColouredVinyl() {
        let items = (0..<10).map { item(100 + $0, $0 < 4 ? ["Vinyl", "LP", "Blue"] : ["Vinyl", "LP"]) }
        let profile = TasteProfile(items)
        XCTAssertEqual(profile.colouredCount, 4)
        var f = ShelfFinding(id: 0, spineText: "X - Y")
        f.release = c(9, ["Vinyl", "LP", "Splatter"])
        Recommender.score(&f, profile: profile)
        XCTAssertTrue(f.reasons.contains("Coloured vinyl, like 40% of your records"))
    }

    func testParsesColourFromDownloadsAndVersions() throws {
        let json = try JSONValue.parse(Data(#"""
        {"id":5,"basic_information":{"id":5,"title":"T","artists":[{"name":"A"}],
          "formats":[{"name":"Vinyl","descriptions":["LP","Album"],"text":"Coke Bottle Clear"}],"labels":[]}}
        """#.utf8))
        XCTAssertTrue(try XCTUnwrap(DiscogsClient.libraryItem(json, kind: .collection)).isColouredVinyl)
        let v = try JSONValue.parse(Data(#"""
        {"id":9,"title":"The Great Divide","format":"LP, Album, Ltd, Beer Bottle Translucent","major_formats":["Vinyl"],
         "released":"2025-01-03","country":"US","catno":"X1","stats":{"community":{"in_collection":120,"in_wantlist":300}}}
        """#.utf8))
        let c = try XCTUnwrap(DiscogsClient.version(v, artist: "Noah Kahan", masterId: 7))
        XCTAssertEqual(c.title, "Noah Kahan - The Great Divide")
        XCTAssertEqual(VinylColour.name(of: c.formats), "Beer Bottle Translucent")
        XCTAssertEqual(c.want, 300)
        XCTAssertEqual(c.year, "2025")
    }

    /// The splash and NOW PLAYING show covers 230 points wide; the 150 px thumbnail went soft.
    func testKeepsFullSizeCover() throws {
        func item(_ extra: String) throws -> DiscogsItem {
            let json = try JSONValue.parse(Data(("{\"id\":5,\"basic_information\":{\"id\":5,\"title\":\"T\",\"artists\":[{\"name\":\"A\"}]," + extra + "\"formats\":[],\"labels\":[]}}").utf8))
            return try XCTUnwrap(DiscogsClient.libraryItem(json, kind: .collection))
        }
        let both = try item(#""thumb":"https://i.discogs.com/t.jpg","cover_image":"https://i.discogs.com/c.jpg","#)
        XCTAssertEqual(both.largeCover, "https://i.discogs.com/c.jpg")
        XCTAssertEqual(both.thumb, "https://i.discogs.com/t.jpg")
        // No artwork: Discogs sends a spacer image, so fall back to the thumbnail.
        let spacer = try item(#""thumb":"https://i.discogs.com/t.jpg","cover_image":"https://st.discogs.com/images/spacer.gif","#)
        XCTAssertEqual(spacer.largeCover, "https://i.discogs.com/t.jpg")
        // A library saved before covers were kept still loads.
        let old = try JSONDecoder().decode(DiscogsItem.self, from: Data(#"{"kind":"collection","releaseId":1,"artist":"A","title":"T","thumb":"t"}"#.utf8))
        XCTAssertNil(old.cover)
        XCTAssertEqual(old.largeCover, "t")
    }
}

final class WhiteLabelTests: XCTestCase {
    /// U2's All I Want Is You listed two promo "White Label" pressings as colour variants.
    func testWhiteLabelIsNotAColour() {
        XCTAssertFalse(VinylColour.isColoured(["Vinyl", "7\"", "45 RPM", "Single", "Promo", "White Label"]))
        XCTAssertTrue(VinylColour.isColoured(["Vinyl", "LP", "White"]))
        XCTAssertTrue(VinylColour.isColoured(["Vinyl", "LP", "White Marbled"]))
    }
}
