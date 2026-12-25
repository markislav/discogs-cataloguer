import XCTest
@testable import CatalogCore

final class CrateStatsTests: XCTestCase {
    private func item(_ id: Int, _ artist: String, year: Int?, formats: [String], kind: DiscogsItem.Kind = .collection,
                      label: String = "Mushroom", styles: [String] = [], added: String? = nil) -> DiscogsItem {
        DiscogsItem(kind: kind, releaseId: id, masterId: nil, artist: artist, title: "T\(id)", year: year,
                    formats: formats, catnos: [], thumb: nil, labels: [label], styles: styles, added: added)
    }

    func testCountsFormatsDecadesAndMonths() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-16T10:00:00Z")!
        let items = [
            item(1, "Jimmy Barnes", year: 1984, formats: ["Vinyl", "LP", "Album"], styles: ["Pub Rock"], added: "2026-12-01T09:00:00-08:00"),
            item(1, "Jimmy Barnes", year: 1984, formats: ["Vinyl", "LP", "Album"]),          // second copy
            item(2, "Jimmy Barnes (2)", year: 1991, formats: ["CD", "Album"], added: "2026-11-20T09:00:00Z"),
            item(3, "Kate Bush", year: 1978, formats: ["Cassette", "Album"], added: "2025-06-01T09:00:00Z"),
            item(4, "Various", year: nil, formats: ["DVD"], label: "Not On Label"),
            item(5, "Someone", year: 2001, formats: ["Vinyl"], kind: .wantlist),
        ]
        let s = CrateStats(items, now: now)
        XCTAssertEqual(s.records, 4)
        XCTAssertEqual(s.copies, 5)
        XCTAssertEqual(s.wanted, 1)
        XCTAssertEqual(s.artists, 2)
        XCTAssertEqual(s.formats.map(\.name), ["Vinyl", "CD", "Cassette", "DVD"])
        XCTAssertEqual(s.decades.map(\.name), ["1970s", "1980s", "1990s"])
        XCTAssertEqual(s.topArtists.first, .init(name: "Jimmy Barnes", count: 2))
        XCTAssertEqual(s.topLabels.map(\.name), ["Mushroom"])
        XCTAssertEqual(s.addedByMonth.count, 12)
        XCTAssertEqual(s.addedByMonth.last, .init(name: "2026-12", count: 1))
        XCTAssertEqual(s.addedThisYear, 2)
        XCTAssertEqual(s.oldest?.artist, "Kate Bush")
        XCTAssertEqual(s.addedLast30Days, 2)
        XCTAssertEqual(s.nextMilestone.target, 25)
        XCTAssertEqual(s.nextMilestone.toGo, 21)
        XCTAssertEqual(s.duplicates.map(\.item.releaseId), [1])
        XCTAssertEqual(s.duplicates.first?.copies, 2)

        XCTAssertEqual(CrateStats.items(items, matching: .artist("Jimmy Barnes")).map(\.releaseId), [1, 2])
        XCTAssertEqual(CrateStats.items(items, matching: .decade(1980)).map(\.releaseId), [1])
        XCTAssertEqual(CrateStats.items(items, matching: .format("Cassette")).map(\.releaseId), [3])
        XCTAssertEqual(CrateStats.items(items, matching: .style("Pub Rock")).map(\.releaseId), [1])
        XCTAssertEqual(CrateStats.items(items, matching: .label("Mushroom")).count, 3)
    }

    func testColouredVinylIsVinylOnly() {
        let items = [
            item(1, "Paramore", year: 2017, formats: ["Vinyl", "LP", "Album", "Red Translucent"]),
            item(2, "Oasis", year: 1996, formats: ["CD", "Single", "Box Set", "Limited Edition", "Gold"]),
            item(3, "Bluey", year: 2023, formats: ["Cassette", "Album", "Pink"]),
            item(4, "U2", year: 1987, formats: ["Vinyl", "LP", "Album"]),
        ]
        XCTAssertEqual(CrateStats(items).colouredCount, 1)
    }

    func testCoverFansAreReadyWithTheStats() {
        let items = (1...6).map { i in
            DiscogsItem(kind: .collection, releaseId: i, masterId: nil, artist: i <= 4 ? "Eurythmics" : "Bangles", title: "T\(i)",
                        year: 1980 + i, formats: ["Vinyl", "LP", i == 2 ? "Red" : "Album"], catnos: [], thumb: nil,
                        labels: ["RCA"], styles: ["Synth-pop"])
        }
        let stats = CrateStats(items)
        XCTAssertEqual(stats.examples[.artist("Eurythmics")]?.map(\.releaseId), [1, 2, 3], "first three, oldest first")
        XCTAssertEqual(stats.examples[.style("Synth-pop")]?.count, 3)
        XCTAssertEqual(stats.colouredCount, 1)
    }

    func testEmptyLibrary() {
        let s = CrateStats([])
        XCTAssertEqual(s.records, 0)
        XCTAssertTrue(s.formats.isEmpty)
        XCTAssertNil(s.oldest)
    }

    func testOfflineItemCheckUsesOnlyTheLibrary() async {
        let index = LibraryIndex([item(9, "Kate Bush", year: 1978, formats: ["Vinyl"])].map {
            DiscogsItem(kind: .collection, releaseId: 9, masterId: nil, artist: $0.artist, title: "The Kick Inside",
                        year: 1978, formats: ["Vinyl"], catnos: [], thumb: nil)
        })
        let hit = await ItemCheck.run(barcodes: ["5099902987927"], coverText: "KATE BUSH\nTHE KICK INSIDE", index: index, discogs: nil)
        XCTAssertEqual(hit?.source, .library)
        let miss = await ItemCheck.run(barcodes: ["5099902987927"], coverText: "SOMETHING ELSE ENTIRELY", index: index, discogs: nil)
        XCTAssertNil(miss)
    }
}

final class CoverReaderTests: XCTestCase {
    func testReaderTidiesMessyCoverTextIntoALibraryMatch() async {
        let owned = DiscogsItem(kind: .collection, releaseId: 7, masterId: nil, artist: "The Go-Betweens", title: "16 Lovers Lane",
                                year: 1988, formats: ["CD"], catnos: [], thumb: nil)
        let index = LibraryIndex([owned])
        // Stylised lettering the plain text match can't make sense of.
        let messy = "tHe gO-bEt\nWEEN5\n1 6 L O V E R S\nLANE ® 1988"
        let without = await ItemCheck.run(barcodes: [], coverText: messy, index: index, discogs: nil)
        let with = await ItemCheck.run(barcodes: [], coverText: messy, index: index, discogs: nil) { _ in
            ItemFacts(artist: "The Go-Betweens", title: "16 Lovers Lane")
        }
        XCTAssertNotEqual(without?.releaseId, 7)
        XCTAssertEqual(with?.releaseId, 7)
        XCTAssertEqual(with?.source, .library)
    }
}
