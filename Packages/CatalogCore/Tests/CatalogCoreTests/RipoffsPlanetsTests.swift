import XCTest
@testable import CatalogCore

/// One shop photo: The Ripoffs' Beatles soundalike LP, with the back of Stokowski's Planets above it.
final class RipoffsPlanetsTests: XCTestCase {
    private func c(_ title: String) -> Candidate {
        Candidate(id: 1, title: title, country: "", year: "", formats: ["Vinyl"], labels: [], catnos: [], identifiers: [])
    }

    func testConductorMustMatch() {
        // Gemini joined conductor and orchestra with " = ", which used to make the orchestra enough.
        let seen = SeenItem(artist: "Leopold Stokowski (Conductor) = Los Angeles Philharmonic Orchestra", title: "The Planets Suite")
        XCTAssertFalse(Recommender.plausible(c("Holst, Zubin Mehta, The Los Angeles Philharmonic Orchestra - The Planets"), seen: seen))
        XCTAssertTrue(Recommender.plausible(c("Holst, Leopold Stokowski, Los Angeles Philharmonic Orchestra* - The Planets"), seen: seen))
        let commas = SeenItem(artist: "Leopold Stokowski (Conductor), Los Angeles Philharmonic Orchestra", title: "The Planets")
        XCTAssertFalse(Recommender.plausible(c("Holst, Zubin Mehta, The Los Angeles Philharmonic Orchestra - The Planets"), seen: commas))
        XCTAssertEqual(Recommender.conductor(in: "conducted by Zubin Mehta"), "mehta")
        XCTAssertNil(Recommender.conductor(in: "Los Angeles Philharmonic Orchestra"))
    }

    func testRomanisedNamesStillWork() {
        XCTAssertEqual(Recommender.nameParts("鄭秀文 = Sammi Cheng").roman, "Sammi Cheng")
        XCTAssertNil(Recommender.nameParts("Leopold Stokowski = Los Angeles Philharmonic Orchestra").roman)
        // The search drops the role word and keeps both names.
        let q = Recommender.lookupQueriesAnyFormat(seen: SeenItem(artist: "Leopold Stokowski (Conductor) = Los Angeles Philharmonic Orchestra", title: "The Planets"))
        XCTAssertEqual(q.first?["q"], "Leopold Stokowski, Los Angeles Philharmonic Orchestra The Planets")
    }

    func testGenreAloneIsAMaybe() {
        let rock = (1...10).map { i in
            DiscogsItem(kind: .collection, releaseId: i, masterId: nil, artist: i <= 3 ? "Fleetwood Mac" : "Band \(i)", title: "Album \(i)", year: nil,
                        formats: ["Vinyl"], catnos: [], thumb: nil, genres: ["Rock"], styles: [])
        }
        let profile = TasteProfile(rock)
        var f = ShelfFinding(id: 0, spineText: "The Ripoffs Golden Age Of The Beatles")
        f.release = c("The Ripoffs - Golden Age Of The Beatles").withDetails(genres: ["Rock"], styles: [], have: 40, want: 20)
        Recommender.score(&f, profile: profile, seenArtist: "The Ripoffs")
        XCTAssertTrue(f.isWorthALook)   // she bought this one, so it stays
        XCTAssertTrue(f.isMaybe)
        var g = ShelfFinding(id: 1, spineText: "Fleetwood Mac Tusk")
        g.release = c("Fleetwood Mac - Tusk").withDetails(genres: ["Rock"], styles: [], have: 1, want: 1)
        Recommender.score(&g, profile: profile, seenArtist: "Fleetwood Mac")
        XCTAssertTrue(g.isWorthALook)
        XCTAssertFalse(g.isMaybe)       // an artist she collects is a real reason
    }
}

/// A floor photo: ABBA's The Visitors and two Eurythmics covers, read with the band name only.
final class ArtistOnlyReadTests: XCTestCase {
    private func c(_ title: String) -> Candidate {
        Candidate(id: 1, title: title, country: "", year: "", formats: ["Vinyl"], labels: [], catnos: [], identifiers: [])
    }

    func testBandNameAloneDoesNotPickAnAlbum() {
        let seen = SeenItem(artist: "Eurythmics", title: "")
        XCTAssertFalse(Recommender.plausible(c("ShinyGrey - Why vs. Eurythmics"), seen: seen))
        XCTAssertFalse(Recommender.plausible(c("Eurythmics - Revenge"), seen: seen))
        // A self-titled album is still fine.
        XCTAssertTrue(Recommender.plausible(c("Eurythmics - Eurythmics"), seen: seen))
    }
}

final class TitleFromArtTests: XCTestCase {
    /// Revenge's cover prints only "EURYTHMICS"; Gemini named it Touch from the art.
    func testFlagsTitlesNamedFromTheArt() throws {
        let json = try JSONValue.parse(Data(#"""
        {"items":[
          {"artist":"Eurythmics","title":"Touch","catalog_number":"","barcode":"","format":"Vinyl","vinyl_colour":"","title_printed":false,"box_2d":[180,130,740,460]},
          {"artist":"ABBA","title":"The Visitors","catalog_number":"","barcode":"","format":"Vinyl","vinyl_colour":"","title_printed":true,"box_2d":[360,360,1000,720]},
          {"artist":"Eurythmics","title":"","catalog_number":"","barcode":"","format":"Vinyl","vinyl_colour":"","title_printed":false,"box_2d":[100,400,500,800]}
        ]}
        """#.utf8))
        let items = SeenItems.items(json)
        XCTAssertEqual(items.map(\.titleFromArt), [true, nil, nil])   // no title, nothing to flag
        // Old saved checks have no flag and still load.
        let old = try JSONDecoder().decode(SeenItem.self, from: Data(#"{"artist":"A","title":"T","catno":"","barcode":"","format":""}"#.utf8))
        XCTAssertNil(old.titleFromArt)
    }
}
