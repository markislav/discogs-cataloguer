import XCTest
@testable import CatalogCore

private func rec(_ id: Int, _ artist: String, _ title: String, year: Int? = 1985, formats: [String] = ["Vinyl", "LP", "Album"],
                 styles: [String] = ["Synth-pop"], label: String = "RCA", added: String = "2024-03-01T10:00:00-08:00") -> DiscogsItem {
    DiscogsItem(kind: .collection, releaseId: id, masterId: nil, artist: artist, title: title, year: year, formats: formats,
                catnos: [], thumb: nil, labels: [label], genres: ["Electronic"], styles: styles, added: added)
}

/// Same sequence every run, so picks are testable.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
}

final class TracklistTests: XCTestCase {
    func testSidesAndLengths() throws {
        let json = try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"tracklist":[
          {"type_":"heading","title":"Side One","position":""},
          {"type_":"track","position":"A1","title":"Thorn In My Side","duration":"4:13"},
          {"type_":"track","position":"A2","title":"In This Town","duration":"4:04"},
          {"type_":"index","title":"Medley","position":"","sub_tracks":[{"type_":"track","position":"B1a","title":"Part One","duration":"1:00"},
                                                                      {"type_":"track","position":"B1b","title":"Part Two","duration":""}]},
          {"type_":"track","position":"B2","title":"When Tomorrow Comes","duration":"4:32"}
        ]}
        """.utf8))
        let tracks = Tracklist.parse(json)
        XCTAssertEqual(tracks.map(\.position), ["A1", "A2", "B1a", "B1b", "B2"])
        let sides = Tracklist.sides(tracks)
        XCTAssertEqual(sides.map(\.label), ["Side A", "Side B"])
        XCTAssertEqual(sides[0].seconds, 253 + 244)
        XCTAssertNil(sides[1].seconds, "a track with no length means no countdown")
        XCTAssertEqual(sides[0].track(at: 260)?.index, 1)
        XCTAssertEqual(sides[0].track(at: 260)?.into, 7)
        XCTAssertNil(sides[0].track(at: 600), "past the end of the side")
    }

    func testPositionsOnCDsAndDiscs() {
        XCTAssertEqual(Tracklist.side(of: "3"), "")
        XCTAssertEqual(Tracklist.side(of: "2-4"), "Disc 2")
        XCTAssertEqual(Tracklist.side(of: "CD1-2"), "Disc 1")
        XCTAssertEqual(Tracklist.side(of: "C3"), "C")
        XCTAssertEqual(Tracklist.seconds("1:02:03"), 3723)
        XCTAssertNil(Tracklist.seconds(""))
    }
}

final class PlayLogTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    func testBackToBackSidesAreOneSpin() {
        var log = PlayLog.adding(releaseId: 1, side: "A", started: t0, ended: t0 + 1200, to: [])
        log = PlayLog.adding(releaseId: 1, side: "B", started: t0 + 1300, ended: t0 + 2500, to: log)
        XCTAssertEqual(log.count, 1)
        XCTAssertEqual(log[0].sides, ["A", "B"])
        XCTAssertEqual(log[0].seconds, 2400)
        // Coming back to it later in the evening is another spin.
        log = PlayLog.adding(releaseId: 1, side: "A", started: t0 + 9000, ended: t0 + 10200, to: log)
        XCTAssertEqual(log.count, 2)
    }

    func testAForgottenSideCountsForFortyMinutesAtMost() {
        let log = PlayLog.adding(releaseId: 1, side: "A", started: t0, ended: t0 + 5 * 3600, to: [])
        XCTAssertEqual(log[0].seconds, 40 * 60)
    }

    func testStatsCountMonthMostPlayedAndWaiting() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_798_000_000)   // late December 2026
        let items = [rec(1, "Eurythmics", "Revenge", added: "2023-01-01T00:00:00Z"), rec(2, "Midnight Oil", "Diesel And Dust", added: "2022-01-01T00:00:00Z"),
                     rec(3, "Bangles", "Everything", added: "2025-06-01T00:00:00Z"),
                     rec(4, "Some Film", "The DVD", formats: ["DVD", "PAL"])]
        let plays = [Play(releaseId: 1, started: now - 3600, ended: now - 2400, sides: ["A"], seconds: 1200),
                     Play(releaseId: 1, started: now - 90_000, ended: now - 88_800, sides: ["A"], seconds: 1200),
                     Play(releaseId: 2, started: now - 40 * 86_400, ended: now - 40 * 86_400 + 600, sides: ["A"], seconds: 600)]
        let s = ListeningStats(plays: plays, items: items, now: now, calendar: cal)
        XCTAssertEqual(s.minutesThisMonth, 40)
        XCTAssertEqual(s.spinsThisMonth, 2)
        XCTAssertEqual(s.recordsThisMonth, 1)
        XCTAssertEqual(s.mostPlayed.first?.item.title, "Revenge")
        XCTAssertEqual(s.neverPlayed.map(\.title), ["Everything"], "DVDs aren't records you put on")
        XCTAssertEqual(s.stylusMinutes, 50)
        XCTAssertEqual(ListeningStats(plays: plays, items: items, stylusCleaned: now - 7200, now: now, calendar: cal).stylusMinutes, 20)
    }
}

final class PlayPickerTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    let now = Date(timeIntervalSince1970: 1_798_000_000)

    func testNeverRepeatsTodayOrTheSameArtist() {
        let items = [rec(1, "Eurythmics", "Revenge"), rec(2, "Eurythmics", "Touch"), rec(3, "Bangles", "Everything"),
                     rec(4, "Pet Shop Boys", "Actually")]
        let plays = [Play(releaseId: 4, started: now - 600, ended: now - 60, sides: ["A"], seconds: 540)]
        for seed in 0..<40 {
            var rng = Seeded(state: UInt64(seed))
            let pick = PlayPicker.pick(from: items, plays: plays, after: items[0], now: now, calendar: cal, using: &rng)
            XCTAssertEqual(pick?.item.title, "Everything", "Touch shares the artist that just played; Actually was on today")
        }
    }

    func testFollowsWhatSheUsuallyPlaysNext() {
        let items = [rec(1, "Eurythmics", "Revenge"), rec(2, "Bangles", "Everything", styles: ["Pop Rock"], label: "CBS"),
                     rec(3, "Pet Shop Boys", "Actually", styles: ["Pop Rock"], label: "EMI")]
        var plays: [Play] = []
        for week in 1...3 {
            let start = now - Double(week) * 7 * 86_400
            plays.append(Play(releaseId: 1, started: start, ended: start + 1200, sides: ["A"], seconds: 1200))
            plays.append(Play(releaseId: 2, started: start + 1500, ended: start + 2700, sides: ["A"], seconds: 1200))
        }
        var wins = 0
        for seed in 0..<50 {
            var rng = Seeded(state: UInt64(seed))
            let pick = PlayPicker.pick(from: items, plays: plays, after: items[0], now: now, calendar: cal, using: &rng)!
            if pick.item.title == "Everything" { wins += 1; XCTAssertTrue(pick.reason.contains("after Revenge"), pick.reason) }
        }
        XCTAssertGreaterThan(wins, 25, "most of the time, not always: chance and long-unplayed records still get a say")
    }

    func testBeenWaitingLeansToTheNeglected() {
        let items = [rec(1, "Eurythmics", "Revenge", added: "2026-12-01T00:00:00Z"),
                     rec(2, "Bangles", "Everything", added: "2019-05-01T00:00:00Z")]
        var rng = Seeded(state: 7)
        let pick = PlayPicker.pick(from: items, plays: [], lean: .waiting, now: now, calendar: cal, using: &rng)
        var counts = [String: Int]()
        for seed in 0..<60 {
            var r = Seeded(state: UInt64(seed))
            counts[PlayPicker.pick(from: items, plays: [], lean: .waiting, now: now, calendar: cal, using: &r)!.item.title, default: 0] += 1
        }
        XCTAssertGreaterThan(counts["Everything"] ?? 0, counts["Revenge"] ?? 0)
        XCTAssertNotNil(pick)
        XCTAssertNil(PlayPicker.pick(from: [], plays: [], using: &rng))
    }
}

final class PickReasonTests: XCTestCase {
    func testNeverClaimsUnplayedForRecordsFromBeforeTheLog() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_798_000_000)       // December 2026
        let logStarted = now - 7 * 86_400
        let old = rec(1, "Sting", "The Dream Of The Blue Turtles", added: "2019-05-01T00:00:00Z")
        var rng = Seeded(state: 3)
        let waiting = PlayPicker.pick(from: [old], plays: [], lean: .waiting, logStarted: logStarted, now: now, calendar: cal, using: &rng)
        XCTAssertEqual(waiting?.reason, "In your crate since 2019")
        let fresh = PlayPicker.pick(from: [old], plays: [], lean: .unfamiliar, logStarted: logStarted, now: now, calendar: cal, using: &rng)
        XCTAssertEqual(fresh?.reason, "Not in your listening log yet")
        // Bought after the log began, so Crate would have seen a play.
        let recent = rec(2, "Bangles", "Everything", added: "2026-12-22T00:00:00Z")
        let newOne = PlayPicker.pick(from: [recent], plays: [], lean: .unfamiliar, logStarted: logStarted, now: now, calendar: cal, using: &rng)
        XCTAssertEqual(newOne?.reason, "You haven't played it since you got it")
    }
}

final class HeardMatchTests: XCTestCase {
    func testArtistNamesMatchLoosely() {
        let items = [rec(1, "Panic! At The Disco", "A Fever You Can't Sweat Out", formats: ["CD", "Album"]),
                     rec(2, "Beyoncé", "Lemonade"), rec(3, "Various", "Now 25"),
                     rec(4, "The Smithereens", "Green Thoughts")]
        XCTAssertEqual(HeardMatch.candidates(artist: "Panic! at the Disco", in: items).map(\.releaseId), [1])
        XCTAssertEqual(HeardMatch.candidates(artist: "Beyonce & JAY-Z", in: items).map(\.releaseId), [2])
        XCTAssertEqual(HeardMatch.candidates(artist: "Smithereens", in: items).map(\.releaseId), [4])
        XCTAssertTrue(HeardMatch.candidates(artist: "Various Artists", in: items).isEmpty, "never 'Various'")
    }

    func testFindsTheTrackAcrossHerCopies() {
        let lists: [Int: [Track]] = [
            10: [Track(position: "A1", title: "Here Comes The Rain Again", seconds: 294)],
            11: [Track(position: "A1", title: "Sweet Dreams (Are Made Of This)", seconds: 216),
                 Track(position: "B3", title: "Thorn In My Side (Remastered 2005)", seconds: 253)],
        ]
        XCTAssertEqual(HeardMatch.locate(song: "Thorn In My Side", in: lists)?.track.position, "B3")
        XCTAssertEqual(HeardMatch.locate(song: "Sweet Dreams (Are Made of This) - 2005 Remaster", in: lists)?.releaseId, 11)
        XCTAssertNil(HeardMatch.locate(song: "Love Is A Stranger", in: lists))
    }
}
