import XCTest
import Foundation
@testable import CatalogCore

final class SeenItemTests: XCTestCase {
    private func item(_ id: Int, _ artist: String, _ title: String, catnos: [String] = [], kind: DiscogsItem.Kind = .collection) -> DiscogsItem {
        DiscogsItem(kind: kind, releaseId: id, masterId: nil, artist: artist, title: title, year: nil,
                    formats: ["CD"], catnos: catnos, thumb: nil)
    }
    private func candidate(_ id: Int, _ title: String) -> Candidate {
        Candidate(id: id, title: title, country: "", year: "", formats: [], labels: [], catnos: [], identifiers: [])
    }

    func testParsesItemsAndConvertsBoxes() throws {
        let json = try JSONValue.parse(Data(#"""
        {"items":[
          {"artist":"鄭秀文 = Sammi","title":"濃情","catalog_number":"0630-17219-4","barcode":"","format":"Cassette","box_2d":[100,50,900,350]},
          {"artist":"","title":"","catalog_number":"","barcode":"","format":"","box_2d":[]},
          {"artist":"Jet","title":"Get Born","catalog_number":"","barcode":"075596 2892 2","format":"CD","box_2d":[0,0,0,0]}
        ]}
        """#.utf8))
        let items = SeenItems.items(json)
        XCTAssertEqual(items.count, 2, "entries with nothing legible are skipped")
        XCTAssertEqual(items[0].display, "鄭秀文 = Sammi – 濃情")
        let box = try XCTUnwrap(items[0].box)
        XCTAssertEqual(box.x, 0.05, accuracy: 1e-9)
        XCTAssertEqual(box.y, 0.1, accuracy: 1e-9, "Gemini's top-left origin becomes Vision's bottom-left")
        XCTAssertEqual(box.width, 0.3, accuracy: 1e-9)
        XCTAssertEqual(box.height, 0.8, accuracy: 1e-9)
        XCTAssertNil(items[1].box, "an empty box is ignored")
        XCTAssertEqual(items[1].barcode, "07559628922")
    }

    func testSeenItemsReplaceFragmentsButKeepPhoneMatches() {
        let index = LibraryIndex([item(1, "Jet", "Get Born"), item(2, "Train", "Drops Of Jupiter"), item(3, "鄭秀文*", "濃情")])
        let ocr = [
            SpineResult(id: 0, text: "JET GET BORN", matches: [index.items[0]]),
            SpineResult(id: 1, text: "TRAIN DROPS OF JUPITER", matches: [index.items[1]]),
            SpineResult(id: 2, text: "nkie", matches: []),
        ]
        let seen = [SeenItem(artist: "Jet", title: "Get Born"), SeenItem(artist: "鄭秀文", title: "濃情"),
                    SeenItem(artist: "Anastacia", title: "Anastacia")]
        let results = index.checkSeen(seen, ocr: ocr)
        XCTAssertEqual(results.map(\.text), ["Jet – Get Born", "鄭秀文 – 濃情", "Anastacia – Anastacia", "TRAIN DROPS OF JUPITER"])
        XCTAssertEqual(results[1].matches.map(\.releaseId), [3], "Chinese names match her collection")
        XCTAssertTrue(results[2].matches.isEmpty)
        XCTAssertEqual(results[2].seen?.artist, "Anastacia")
        XCTAssertEqual(Set(results.map(\.id)).count, results.count)
    }

    func testPhoneReadOfASpineGeminiSawAddsNoSecondMatch() {
        let index = LibraryIndex([item(1, "Matchbox Twenty", "Yourself Or Someone Like You"), item(2, "Sylvester", "Someone Like You")])
        let ocr = [SpineResult(id: 0, text: "matchbox 20 yourself or someone like you Lava Records", matches: [index.items[1]])]
        let results = index.checkSeen([SeenItem(artist: "Matchbox 20", title: "Yourself Or Someone Like You")], ocr: ocr)
        XCTAssertEqual(results.flatMap(\.matches).map(\.releaseId), [1])
    }

    func testPlausibleWorksInAnyScript() {
        let seen = SeenItem(artist: "鄭秀文 = Sammi Cheng", title: "濃情")
        XCTAssertTrue(Recommender.plausible(candidate(1, "鄭秀文* - 濃情"), seen: seen))
        XCTAssertTrue(Recommender.plausible(candidate(2, "Sammi Cheng - 濃情"), seen: seen))
        XCTAssertFalse(Recommender.plausible(candidate(3, "Samm Henshaw - Samm Henshaw"), seen: seen))
        XCTAssertFalse(Recommender.plausible(candidate(4, "鄭秀文* - 放低"), seen: seen))
        XCTAssertEqual(Recommender.lookupQueries(seen: SeenItem(artist: "鄭秀文 = Sammi Cheng", title: "濃情", catno: "0630-17219-4")),
                       [["catno": "0630-17219-4"], ["q": "鄭秀文 濃情"], ["q": "Sammi Cheng 濃情"]])
        // A CD on the shelf is looked for as a CD first (not the LP of the same album).
        XCTAssertEqual(Recommender.lookupQueries(seen: SeenItem(artist: "U2", title: "How To Dismantle An Atomic Bomb", format: "Compact Disc")),
                       [["q": "U2 How To Dismantle An Atomic Bomb", "format": "CD"], ["q": "U2 How To Dismantle An Atomic Bomb"]])
    }

    func testDisplayNameDropsDiscogsStar() {
        XCTAssertEqual(DisplayName.clean("鄭秀文* - 濃情"), "鄭秀文 - 濃情")
        XCTAssertEqual(DisplayName.clean("Prince And The Revolution*"), "Prince And The Revolution")
        XCTAssertEqual(DisplayName.clean("*NSYNC"), "*NSYNC")
    }

    func testSingleCoverReadByGeminiFindsItOnDiscogs() async {
        struct Search: DiscogsSearching {
            func searchCandidates(_ params: [String: String]) async throws -> [Candidate] {
                guard params["catno"] == "0630-17219-4" else { return [] }
                return [Candidate(id: 99, title: "鄭秀文* - 濃情", country: "", year: "1996", formats: [], labels: [],
                                  catnos: [], identifiers: [])]
            }
            func identifierValues(_ releaseId: Int) async throws -> [String] { [] }
        }
        let verdict = await ItemCheck.run(barcodes: [], coverText: "SAMMi\nUPC#0630-17219-4", index: LibraryIndex([]),
                                          discogs: Search(), seen: SeenItem(artist: "鄭秀文", title: "濃情", catno: "0630-17219-4"))
        XCTAssertEqual(verdict?.releaseId, 99)
        XCTAssertEqual(verdict?.ownership, .notOwned)
    }
}

final class HaulSeenTests: XCTestCase {
    struct Search: DiscogsSearching {
        let hits: [Candidate]
        func searchCandidates(_ params: [String: String]) async throws -> [Candidate] { hits }
        func identifierValues(_ releaseId: Int) async throws -> [String] { [] }
    }
    private func c(_ id: Int, _ title: String) -> Candidate {
        Candidate(id: id, title: title, country: "", year: "", formats: ["Cassette"], labels: [], catnos: [], identifiers: [])
    }

    func testWrongArtistIsNeverReadyToAdd() async throws {
        let region = HaulRegion(box: Box(x: 0, y: 0, width: 1, height: 1), barcodes: [], text: "SAMMI")
        let seen = SeenItem(artist: "鄭秀文 = Sammi", title: "放低")
        let (status, _) = try await HaulIdentifier.identify(region, discogs: Search(hits: [c(1, "Samm Henshaw - Samm Henshaw")]), seen: seen)
        XCTAssertEqual(status, .notFound)

        let (right, _) = try await HaulIdentifier.identify(region, discogs: Search(hits: [c(1, "Samm Henshaw - Samm Henshaw"), c(2, "鄭秀文* - 放低")]), seen: seen)
        if case .identified(let top) = right { XCTAssertEqual(top.id, 2) }
        else if case .choose(let options) = right { XCTAssertEqual(options.map(\.id), [2]) }
        else { XCTFail("\(right)") }
    }
}

final class BarcodePaddingTests: XCTestCase {
    func testPaddedBarcodeMatchesDiscogsSpelling() {
        let c = Candidate(id: 1, title: "Blink-182 - Take Off Your Pants And Jacket", country: "Europe", year: "2026",
                          formats: ["Vinyl", "LP", "Vinyl", "LP"], labels: ["Geffen Records"],
                          catnos: ["00881061118497"], identifiers: ["0 881061 118497"])
        let ranked = Matcher.rank([c], evidence: Evidence(barcodes: ["00881061118497"]))
        XCTAssertTrue(ranked[0].reasons.contains("Barcode matches"))
        XCTAssertEqual(c.formatLine, "Vinyl, LP")
    }
}

final class InitialismTests: XCTestCase {
    func testTatuDoesNotMatchAnotherBestOf() {
        let tatu = DiscogsItem(kind: .collection, releaseId: 7, masterId: nil, artist: "t.A.T.u.", title: "The Best",
                               year: 2006, formats: ["CD"], catnos: [], thumb: nil)
        let index = LibraryIndex([tatu])
        XCTAssertTrue(index.match(text: "12772 BEST OF GINA JEFFREYS ...SO FAR t u").isEmpty)
        XCTAssertEqual(index.match(text: "t.A.T.u. The Best").map(\.releaseId), [7])
        XCTAssertEqual(Text.tokens("t.A.T.u. R.E.M.", dropStopwords: false), ["tatu", "rem"])
    }
}

final class VolumeTests: XCTestCase {
    func testDifferentVolumeIsNotTheSameRelease() {
        let one = Candidate(id: 1, title: "Genesis - Live / The Way We Walk (Volume One: The Shorts)", country: "UK", year: "1992",
                            formats: ["CD"], labels: ["Virgin"], catnos: ["GENCD 4"], identifiers: [])
        XCTAssertFalse(Recommender.plausible(one, for: "GEN CD 5 GENESIS • LIVE/THE WAY WE WALK VOLUME TWO: THE LONGS VIRGIN RECORDS"))
        XCTAssertTrue(Recommender.plausible(one, for: "GENESIS LIVE THE WAY WE WALK VOLUME ONE THE SHORTS"))
        XCTAssertFalse(Recommender.plausible(one, seen: SeenItem(artist: "Genesis", title: "Live / The Way We Walk Volume Two: The Longs")))
    }
}

final class SelfTitledTests: XCTestCase {
    func testOneWordSelfTitledNeedsMoreThanTheWord() {
        let train = DiscogsItem(kind: .collection, releaseId: 9, masterId: nil, artist: "Train", title: "Train",
                                year: 1998, formats: ["CD"], catnos: [], thumb: nil)
        let index = LibraryIndex([train])
        XCTAssertTrue(index.match(text: "Love Train").isEmpty)
        XCTAssertTrue(index.match(text: "Midnight Train To Georgia").isEmpty)
        XCTAssertEqual(index.match(text: "Train Train").map(\.releaseId), [9])
        XCTAssertEqual(index.match(text: "TRAIN").map(\.releaseId), [9])
    }

    func testLoneOCRWordDoesNotJoinGeminiList() {
        let train = DiscogsItem(kind: .collection, releaseId: 9, masterId: nil, artist: "Train", title: "Train",
                                year: 1998, formats: ["CD"], catnos: [], thumb: nil)
        let index = LibraryIndex([train])
        let ocr = [SpineResult(id: 0, text: "TRAIN", matches: [train])]
        let seen = [SeenItem(artist: "Frank Sinatra", title: "Songs For Swingin' Lovers!")]
        XCTAssertFalse(index.checkSeen(seen, ocr: ocr).contains { !$0.matches.isEmpty })
    }
}

final class ListingPhotoTests: XCTestCase {
    private func item(_ id: Int, _ artist: String, _ title: String) -> DiscogsItem {
        DiscogsItem(kind: .collection, releaseId: id, masterId: nil, artist: artist, title: title,
                    year: 1980, formats: ["Vinyl"], catnos: [], thumb: nil)
    }

    func testTitleInsideAnotherCoverNeedsTheArtist() {
        let index = LibraryIndex([item(1, "David Bowie", "Let's Dance"), item(2, "Jimmy Barnes", "Good Times"),
                                  item(3, "Amy Winehouse", "Back To Black")])
        XCTAssertTrue(index.match(text: "The New World Theatre Let's Dance To The 30's And 40's").isEmpty)
        XCTAssertTrue(index.match(text: "For The Good Times").isEmpty)
        XCTAssertTrue(index.match(text: "BUY VOL TWO GET VOL ONE BACK TO BLACK MILLION SELLERS OF THE 60'S").isEmpty)
        XCTAssertEqual(index.match(text: "David Bowie Let's Dance").map(\.releaseId), [1])
        XCTAssertEqual(index.match(text: "LET'S DANCE AML 3029").map(\.releaseId), [1])
    }

    func testPickReasonsUseWholeArtistNames() {
        let items = [item(1, "Sting", "Nothing Like The Sun"), item(2, "Guster", "Lost And Gone Forever"),
                     item(3, "The Beatles", "Abbey Road"), item(4, "Unknown Artist", "Parade Of Pops")]
        let profile = TasteProfile(items)
        XCTAssertNil(profile.knownArtist(in: "Mitch Miller Christmas Sing-Along"))
        XCTAssertNil(profile.knownArtist(in: "The Impressions Chart Busters"))
        XCTAssertNil(profile.knownArtist(in: "Unknown Artist"))
        XCTAssertEqual(profile.knownArtist(in: "The Beatles")?.name, "The Beatles")
    }
}

final class ListingMatchTests: XCTestCase {
    private func c(_ title: String) -> Candidate {
        Candidate(id: 1, title: title, country: "AU", year: "1970", formats: ["Vinyl"], labels: [], catnos: [], identifiers: [])
    }

    func testWrongDiscogsHitsAreRejected() {
        XCTAssertFalse(Recommender.plausible(c("Billy Joel - Greatest Hits Volume I & Volume II"), seen: SeenItem(artist: "Billy Field", title: "17 Hits")))
        XCTAssertFalse(Recommender.plausible(c("Mapache - Swinging Stars"), seen: SeenItem(artist: "", title: "Swinging Stars")))
        XCTAssertFalse(Recommender.plausible(c("The Rezillos - Top Of The Pops"), seen: SeenItem(artist: "Various", title: "Top Of The Pops")))
        XCTAssertFalse(Recommender.plausible(c("Various - Mersey Beat '62-'64 [The Sound Of Liverpool]"), seen: SeenItem(artist: "", title: "The Mersey Sound")))
    }

    func testRightDiscogsHitsStillPass() {
        XCTAssertTrue(Recommender.plausible(c("The Seekers - The Seekers' Greatest Hits"), seen: SeenItem(artist: "The Seekers", title: "Greatest Hits")))
        XCTAssertTrue(Recommender.plausible(c("Various - Twenty Golden Oldies"), seen: SeenItem(artist: "", title: "Twenty Golden Oldies")))
        XCTAssertTrue(Recommender.plausible(c("Pat Boone - Look Ahead"), seen: SeenItem(artist: "Pat Boone", title: "Look Ahead")))
        XCTAssertTrue(Recommender.plausible(c("Marty Gold - Moog Plays The Beatles"), seen: SeenItem(artist: "", title: "Moog Plays The Beatles")))
        XCTAssertFalse(Recommender.plausible(c("Mitch Miller & The Gang - Christmas Sing-Along With Mitch"),
                                             seen: SeenItem(artist: "Mitch Miller", title: "Sing Along With Mitch")))
        XCTAssertTrue(Recommender.plausible(c("Bill Haley And His Comets - Bill Haley's Greatest Hits!"), seen: SeenItem(artist: "Bill Haley", title: "Greatest Hits")))
    }

    func testTracklistLineIsNotHerCopy() {
        let seekers = DiscogsItem(kind: .collection, releaseId: 5, masterId: nil, artist: "The Seekers", title: "A World Of Our Own",
                                  year: 1965, formats: ["Vinyl"], catnos: [], thumb: nil)
        let index = LibraryIndex([seekers])
        let ocr = [SpineResult(id: 0, text: "FRANKI FRANKIE Rowhide LAINE dusty WORLD OF OUR OWN FLL NEVER FIND", matches: [seekers])]
        XCTAssertTrue(index.checkSeen([SeenItem(artist: "Frankie Laine", title: "Golden Highlights")], ocr: ocr).allSatisfy { $0.matches.isEmpty })
    }
}

final class SeenArtistTasteTests: XCTestCase {
    func testTitleNamingAnArtistIsNotThatArtist() {
        let beatles = DiscogsItem(kind: .collection, releaseId: 1, masterId: nil, artist: "The Beatles", title: "Abbey Road",
                                  year: 1969, formats: ["Vinyl"], catnos: [], thumb: nil)
        let profile = TasteProfile([beatles])
        var f = ShelfFinding(id: 0, spineText: "Moog Plays The Beatles")
        Recommender.score(&f, profile: profile, seenArtist: "")
        XCTAssertTrue(f.reasons.isEmpty)
    }
}

/// Two copies of one album in a photo (an original and a reissue of Bad, side by side).
final class TwoCopiesTests: XCTestCase {
    private let left = Box(x: 0.05, y: 0.35, width: 0.45, height: 0.35)
    private let right = Box(x: 0.48, y: 0.3, width: 0.47, height: 0.38)

    func testSideBySideCopiesAreTwoRows() {
        let index = LibraryIndex([])
        let seen = [SeenItem(artist: "Michael Jackson", title: "Bad", catno: "450290 1", box: left),
                    SeenItem(artist: "Michael Jackson", title: "Bad", box: right)]
        XCTAssertEqual(index.checkSeen(seen, photos: [0, 0], ocr: []).count, 2)
    }

    func testOwnedCopiesBothShow() {
        let owned = DiscogsItem(kind: .collection, releaseId: 7, masterId: nil, artist: "Michael Jackson", title: "Bad",
                                year: nil, formats: ["Vinyl"], catnos: [], thumb: nil)
        let index = LibraryIndex([owned])
        let seen = [SeenItem(artist: "Michael Jackson", title: "Bad", box: left),
                    SeenItem(artist: "Michael Jackson", title: "Bad", box: right)]
        XCTAssertEqual(index.checkSeen(seen, photos: [0, 0], ocr: []).map { $0.matches.count }, [1, 1])
    }

    func testSameAlbumListedTwiceOrInTwoPhotosIsOne() {
        let index = LibraryIndex([])
        let twice = [SeenItem(artist: "Michael Jackson", title: "Bad", box: left),
                     SeenItem(artist: "Michael Jackson", title: "Bad", box: left)]
        XCTAssertEqual(index.checkSeen(twice, photos: [0, 0], ocr: []).count, 1, "the same spot read twice")
        let twoPhotos = [SeenItem(artist: "Michael Jackson", title: "Bad", box: left),
                         SeenItem(artist: "Michael Jackson", title: "Bad", box: right)]
        XCTAssertEqual(index.checkSeen(twoPhotos, photos: [0, 1], ocr: []).count, 1, "overlapping shelf photos")
        let noBoxes = [SeenItem(artist: "Michael Jackson", title: "Bad"), SeenItem(artist: "Michael Jackson", title: "Bad")]
        XCTAssertEqual(index.checkSeen(noBoxes, ocr: []).count, 1)
    }

    func testPrintedCodesPinThePressing() {
        let original = Candidate(id: 1, title: "Michael Jackson - Bad", country: "Europe", year: "1987", formats: ["Vinyl"],
                                 labels: ["Epic"], catnos: ["EPC 450290 1"], identifiers: ["5099745029013"])
        XCTAssertTrue(Recommender.pinsPressing(SeenItem(artist: "Michael Jackson", title: "Bad", catno: "450290 1"), original))
        XCTAssertTrue(Recommender.pinsPressing(SeenItem(artist: "Michael Jackson", title: "Bad", barcode: "5099745029013"), original))
        XCTAssertFalse(Recommender.pinsPressing(SeenItem(artist: "Michael Jackson", title: "Bad"), original), "the front alone")
        XCTAssertFalse(Recommender.pinsPressing(SeenItem(artist: "Michael Jackson", title: "Bad", barcode: "888751437418"), original),
                       "the 2015 reissue's barcode")
    }
}

/// A record shop's 48-cover listing grid.
final class ListingGridTests: XCTestCase {
    private func c(_ t: String) -> Candidate {
        Candidate(id: 1, title: t, country: "", year: "", formats: ["Vinyl", "LP", "Album"], labels: [], catnos: [], identifiers: [])
    }

    func testBracketedSubtitlesAndLongerTitles() {
        XCTAssertTrue(Recommender.plausible(c("Fred again.. - Actual Life (April 14 - December 17 2020)"),
                                            seen: SeenItem(artist: "Fred again..", title: "actual life")))
        XCTAssertTrue(Recommender.plausible(c("Tyler, The Creator - Scum Fuck Flower Boy"),
                                            seen: SeenItem(artist: "Tyler, The Creator", title: "Flower Boy")))
        XCTAssertTrue(Recommender.plausible(c("ABBA - Gold (Greatest Hits)"), seen: SeenItem(artist: "ABBA", title: "Gold")))
        XCTAssertFalse(Recommender.plausible(c("Prince - Purple Rain"), seen: SeenItem(artist: "Prince", title: "Rain")),
                       "a one-word ending isn't enough")
    }

    func testRepeatsInABigPhotoAreOneRecord() {
        var seen = (0..<12).map { i in
            SeenItem(artist: "Artist \(i)", title: "Album \(i)", box: Box(x: Double(i % 4) / 4, y: Double(i / 4) / 3, width: 0.24, height: 0.32))
        }
        seen.append(SeenItem(artist: "Artist 3", title: "Album 3", box: Box(x: 0.5, y: 0.66, width: 0.24, height: 0.32)))
        XCTAssertEqual(LibraryIndex([]).checkSeen(seen, photos: Array(repeating: 0, count: seen.count), ocr: []).count, 12)
    }
}

/// Christine's MFP "Honky Tonk Piano Time" (Australian, MFP 5762): no artist on the front,
/// Gemini read it as Various. Discogs only has it as Roger Dene's album.
final class HonkyTonkTests: XCTestCase {
    private func hit(_ title: String) -> Candidate {
        Candidate(id: 1, title: title, country: "US", year: "1955", formats: ["Vinyl", "LP"], labels: [], catnos: [], identifiers: [])
    }
    private let seen = SeenItem(artist: "Various", title: "Honky Tonk Piano Time")

    func testShorterTitleByAnotherArtistIsNotIt() {
        XCTAssertFalse(Recommender.plausible(hit("\"Knuckles\" O'Toole (Mr. \"Honky Tonk\" Himself) And Orchestra - Honky Tonk Piano"), seen: seen))
    }

    func testTheWholeTitleByOnePianistStillMatches() {
        XCTAssertTrue(Recommender.plausible(hit("Roger Dene - Honky Tonk Piano Time"), seen: seen))
    }

    func testVariousIsLeftOutOfTheSearch() {
        let q = Recommender.lookupQueries(seen: seen).compactMap { $0["q"] }
        XCTAssertEqual(q.first, "Honky Tonk Piano Time")
    }
}

/// A Savers cassette spine reading "Dire Straits Alchemy": Discogs titles it "Alchemy - Dire Straits Live".
final class SubtitleTellingWordTests: XCTestCase {
    private func hit(_ title: String) -> Candidate {
        Candidate(id: 1, title: title, country: "UK", year: "1984", formats: ["Cassette", "Album"], labels: [], catnos: [], identifiers: [])
    }

    func testSubtitleRestatingTheBandIsFine() {
        XCTAssertTrue(Recommender.plausible(hit("Dire Straits - Alchemy - Dire Straits Live"),
                                            seen: SeenItem(artist: "Dire Straits", title: "Alchemy")))
    }

    func testOtherTellingSubtitlesStillNeedPrinting() {
        XCTAssertFalse(Recommender.plausible(hit("Dire Straits - Alchemy - Live Remixes"),
                                             seen: SeenItem(artist: "Dire Straits", title: "Alchemy")))
    }
}
