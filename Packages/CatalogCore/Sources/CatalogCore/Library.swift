import Foundation

/// One release from the owner's Discogs collection or wantlist, cached on the phone
/// so in-store checks work offline.
public struct DiscogsItem: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable { case collection, wantlist }

    public let kind: Kind
    public let releaseId: Int
    public let masterId: Int?
    public let artist: String
    public let title: String
    public let year: Int?
    public let formats: [String]       // e.g. ["CD", "Album"]
    public let catnos: [String]
    public let thumb: String?
    /// The full-size cover (Discogs' cover_image). Thumbnails are 150 px and go soft when shown big.
    public var cover: String?
    public var labels: [String] = []
    public var genres: [String] = []
    public var styles: [String] = []
    /// When it was added to the collection or wantlist (ISO 8601, as Discogs gives it).
    public var added: String?

    public var id: String { "\(kind.rawValue)-\(releaseId)" }
    /// A coloured vinyl pressing, by Discogs' format text.
    /// Coloured vinyl only: a red cassette shell or a "Limited Edition" CD box isn't what the
    /// My crate row means (it once counted 7 CDs and 5 cassettes).
    public var isColouredVinyl: Bool { CrateStats.format(of: formats) == "Vinyl" && VinylColour.isColoured(formats) }
    public var primaryFormat: String { formats.first ?? "?" }
    /// The sharpest cover we have, for anything shown larger than a list row.
    public var largeCover: String? { cover ?? thumb }

    public init(kind: Kind, releaseId: Int, masterId: Int?, artist: String, title: String, year: Int?,
                formats: [String], catnos: [String], thumb: String?,
                labels: [String] = [], genres: [String] = [], styles: [String] = [], added: String? = nil,
                cover: String? = nil) {
        self.kind = kind; self.releaseId = releaseId; self.masterId = masterId; self.artist = artist
        self.title = title; self.year = year; self.formats = formats; self.catnos = catnos; self.thumb = thumb
        self.labels = labels; self.genres = genres; self.styles = styles; self.added = added
        self.cover = cover
    }

    enum CodingKeys: String, CodingKey {
        case kind, releaseId, masterId, artist, title, year, formats, catnos, thumb, cover, labels, genres, styles, added
    }

    /// Tolerates caches saved by older versions (no labels/genres/styles).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        releaseId = try c.decode(Int.self, forKey: .releaseId)
        masterId = try c.decodeIfPresent(Int.self, forKey: .masterId)
        artist = try c.decode(String.self, forKey: .artist)
        title = try c.decode(String.self, forKey: .title)
        year = try c.decodeIfPresent(Int.self, forKey: .year)
        formats = try c.decodeIfPresent([String].self, forKey: .formats) ?? []
        catnos = try c.decodeIfPresent([String].self, forKey: .catnos) ?? []
        thumb = try c.decodeIfPresent(String.self, forKey: .thumb)
        cover = try c.decodeIfPresent(String.self, forKey: .cover)
        labels = try c.decodeIfPresent([String].self, forKey: .labels) ?? []
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        styles = try c.decodeIfPresent([String].self, forKey: .styles) ?? []
        added = try c.decodeIfPresent(String.self, forKey: .added)
    }
}

public struct Library: Codable, Sendable {
    public var username: String
    public var items: [DiscogsItem]
    public var syncedAt: Date?
    /// What the download kept. 2: vinyl colour text. 3: full-size covers. An older copy is downloaded again.
    public var version: Int?
    public static let currentVersion = 3
    public init(username: String = "", items: [DiscogsItem] = [], syncedAt: Date? = nil, version: Int? = nil) {
        self.username = username; self.items = items; self.syncedAt = syncedAt; self.version = version
    }

    /// Collection cover thumbnails, most recently added first, one per release.
    public func recentCovers(limit: Int = 40) -> [DiscogsItem] {
        var seen = Set<Int>()
        let withCovers = items.enumerated().filter { $0.element.kind == .collection && !($0.element.thumb ?? "").isEmpty }
        return withCovers
            .sorted { a, b in
                // Newest first; items without a date (older caches) keep their list order, newest last.
                let da = a.element.added ?? "", db = b.element.added ?? ""
                return da != db ? da > db : a.offset > b.offset
            }
            .map(\.element)
            .filter { seen.insert($0.releaseId).inserted }
            .prefix(limit)
            .map { $0 }
    }
    public var collectionCount: Int { items.filter { $0.kind == .collection }.count }
    public var wantlistCount: Int { items.filter { $0.kind == .wantlist }.count }
}

/// What the owner already has, for one release found by barcode.
public enum Ownership: Sendable, Equatable, Codable {
    /// This exact release is in the collection.
    case ownExact([DiscogsItem])
    /// Same album (Discogs master), different release: owned copies listed.
    case ownAlbum([DiscogsItem])
    /// Not owned, but on the wantlist (exact release or same album).
    case wanted([DiscogsItem])
    case notOwned
}

/// A line of text on a spine and what it matched in the library.
public struct SpineResult: Sendable, Identifiable, Equatable, Codable {
    public let id: Int
    public let text: String
    public let matches: [DiscogsItem]       // best first; empty = no match
    /// Set when Gemini read the item: what it said is printed on it.
    public var seen: SeenItem? = nil
    /// She has this album, but not in the colour the sticker names: her copies. The spine is then
    /// looked up on Discogs like one she doesn't own, so the coloured pressing can be a pick.
    public var ownedInOtherColour: [DiscogsItem]? = nil
    public var owned: [DiscogsItem] { matches.filter { $0.kind == .collection } }
    public var wanted: [DiscogsItem] { matches.filter { $0.kind == .wantlist } }
}

/// Recognised text with its position (Vision's normalised coordinates are fine).
public struct TextLine: Sendable {
    public let text: String
    public let midX: Double
    public let midY: Double
    public let height: Double
    public init(text: String, midX: Double, midY: Double, height: Double) {
        self.text = text; self.midX = midX; self.midY = midY; self.height = height
    }
}

public struct LibraryIndex: Sendable {
    public let items: [DiscogsItem]
    private let byRelease: [Int: [DiscogsItem]]
    private let byMaster: [Int: [DiscogsItem]]
    private let prepared: [Prepared]

    struct Prepared: Sendable {
        let item: DiscogsItem
        let artist: [String]
        let title: [String]
        let catnoKeys: [String]
        /// Catalogue numbers that are mostly digits ("9362-45901-2" → "9362459012").
        let catnoDigits: [String]
    }

    public init(_ items: [DiscogsItem]) {
        self.items = items
        byRelease = Dictionary(grouping: items, by: \.releaseId)
        byMaster = Dictionary(grouping: items.filter { $0.masterId != nil }, by: { $0.masterId! })
        prepared = items.map { item in
            Prepared(item: item,
                     artist: Text.artistTokens(item.artist),
                     title: Text.tokens(item.title, dropStopwords: true),
                     catnoKeys: item.catnos.map(Norm.key).filter { $0.count >= 4 && Norm.digits($0).count >= 2 },
                     catnoDigits: item.catnos.map(Norm.digits).filter { $0.count >= 8 })
        }
    }

    // MARK: Barcode check (exact)

    public func ownership(releaseId: Int, masterId: Int?) -> Ownership {
        let exact = byRelease[releaseId] ?? []
        let album = masterId.flatMap { byMaster[$0] } ?? []
        let ownedExact = exact.filter { $0.kind == .collection }
        if !ownedExact.isEmpty { return .ownExact(ownedExact) }
        let ownedAlbum = album.filter { $0.kind == .collection }
        if !ownedAlbum.isEmpty { return .ownAlbum(ownedAlbum) }
        let wanted = (exact + album).filter { $0.kind == .wantlist }
        if !wanted.isEmpty { return .wanted(Array(Set(wanted))) }
        return .notOwned
    }

    /// Best ownership across all releases sharing a barcode.
    public func ownership(of candidates: [Candidate]) -> Ownership {
        let results = candidates.map { ownership(releaseId: $0.id, masterId: $0.masterId) }
        func collect(_ pick: (Ownership) -> [DiscogsItem]?) -> [DiscogsItem] {
            Array(Set(results.compactMap(pick).flatMap { $0 })).sorted { $0.releaseId < $1.releaseId }
        }
        let exact = collect { if case .ownExact(let i) = $0 { return i }; return nil }
        if !exact.isEmpty { return .ownExact(exact) }
        let album = collect { if case .ownAlbum(let i) = $0 { return i }; return nil }
        if !album.isEmpty { return .ownAlbum(album) }
        // Not linked on Discogs: the same artist and title in her library still counts as this album.
        let byName = candidates.prefix(5).flatMap { match(text: DisplayName.clean($0.title), limit: 2) }
        if case let owned = byName.filter({ $0.kind == .collection }), !owned.isEmpty { return .ownAlbum(Array(Set(owned))) }
        let wanted = collect { if case .wanted(let i) = $0 { return i }; return nil }
        if !wanted.isEmpty { return .wanted(wanted) }
        if case let w = byName.filter({ $0.kind == .wantlist }), !w.isEmpty { return .wanted(Array(Set(w))) }
        return .notOwned
    }

    // MARK: Search (typed, offline)

    /// Her collection and wantlist as she types: every word typed must start a word of the artist or
    /// title ("jag pill"), or the text is part of a catalogue number. Collection first.
    public func search(_ query: String, limit: Int = 30) -> [DiscogsItem] {
        let words = Text.tokens(query, dropStopwords: false)
        let key = Norm.key(query)
        guard !words.isEmpty else { return [] }
        var seen = Set<String>()
        var hits: [(item: DiscogsItem, rank: Int)] = []
        for p in prepared where !seen.contains(p.item.id) {
            let artist = Text.tokens(p.item.artist, dropStopwords: false)
            let all = artist + Text.tokens(p.item.title, dropStopwords: false)
            if words.allSatisfy({ w in all.contains { $0.hasPrefix(w) } }) {
                // Artist starting with what she typed ranks first, then title matches.
                let rank = artist.first?.hasPrefix(words[0]) == true ? 0 : 1
                hits.append((p.item, rank)); seen.insert(p.item.id)
            } else if key.count >= 4, p.item.catnos.contains(where: { Norm.key($0).contains(key) }) {
                hits.append((p.item, 2)); seen.insert(p.item.id)
            }
        }
        return hits.sorted { a, b in
            if a.item.kind != b.item.kind { return a.item.kind == .collection }
            if a.rank != b.rank { return a.rank < b.rank }
            let an = a.item.displayArtist.lowercased(), bn = b.item.displayArtist.lowercased()
            return an != bn ? an < bn : a.item.title.lowercased() < b.item.title.lowercased()
        }
        .prefix(limit).map(\.item)
    }

    // MARK: Spine text check (fuzzy, offline)

    /// Library items whose artist and title (or catalogue number) appear in `text`.
    public func match(text: String, limit: Int = 3) -> [DiscogsItem] {
        let spine = Text.tokens(text, dropStopwords: false)
        let spineKey = Norm.key(text)
        // Chinese, Japanese and Korean names are short in characters but say a lot.
        let nonLatin = spine.joined().filter { !$0.isASCII }.count
        guard spine.count >= 1, spineKey.count >= 4 || nonLatin >= 2 else { return [] }

        // Long digit runs on the spine: catalogue numbers, often with a misread last character
        // ("936245901Z" for 9362-45901-2).
        let digitRuns = text.split { !$0.isNumber }.map(String.init).filter { $0.count >= 8 }

        var scored: [(DiscogsItem, Double)] = []
        for p in prepared {
            if p.catnoKeys.contains(where: { spineKey.contains($0) }) {
                scored.append((p.item, 2)); continue
            }
            if p.catnoDigits.contains(where: { cat in
                digitRuns.contains { run in run == cat || (cat.hasPrefix(run) && cat.count - run.count <= 1) }
            }) {
                scored.append((p.item, 1.9)); continue
            }
            guard !p.title.isEmpty else { continue }
            let titleHit = Text.coverage(p.title, in: spine)
            guard titleHit >= 0.75 else { continue }
            let artistHit = p.artist.isEmpty ? 0 : Text.coverage(p.artist, in: spine)
            // Short or generic titles ("Live", "Greatest Hits", "The Best Of") need the artist too.
            let distinctive = p.title.filter { !Text.generic.contains($0) }
            let strongTitle = distinctive.count >= 2 && distinctive.joined().count >= 9
            guard artistHit >= 0.5 || (strongTitle && titleHit == 1) else { continue }
            // With no artist on the line, the line has to be the title: a long title like "Let's
            // Dance" turns up inside other covers' text ("Let's Dance To The 30's And 40's", a
            // tracklist) far too often. Catalogue numbers and other short scraps don't count.
            if artistHit < 0.5 {
                let titleWords = Set(p.title)
                // Short scraps ("AML", "EMI") are usually a label or catalogue prefix; short real words
                // ("For", "To") still count, so "For The Good Times" isn't "Good Times".
                let extra = spine.filter { w in
                    !titleWords.contains(w) && !Text.stopwords.contains(w) && !w.contains(where: \.isNumber)
                        && (w.count > 3 || Text.generic.contains(w))
                }
                guard extra.isEmpty else { continue }
            }
            // A short self-titled album ("Train – Train") matches any text with that one word in it,
            // like a tracklist's "Love Train". Ask for the name twice, or nothing else on the line.
            if !strongTitle, !p.artist.isEmpty, Set(p.artist) == Set(p.title) {
                let name = Set(p.title)
                let hits = spine.filter { name.contains($0) }.count
                let others = spine.filter { !name.contains($0) && !Text.stopwords.contains($0) }
                guard hits >= 2 * name.count || others.isEmpty else { continue }
            }
            scored.append((p.item, titleHit * 0.6 + artistHit * 0.4))
        }
        // Prefer collection over wantlist at equal score, then by release id for stability.
        return scored.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            if $0.0.kind != $1.0.kind { return $0.0.kind == .collection }
            return $0.0.releaseId < $1.0.releaseId
        }
        .prefix(limit).map(\.0)
    }

    /// Items Gemini listed in a photo, matched against the library, plus anything the phone's own
    /// reading matched that Gemini missed. The phone's unmatched fragments are dropped: Gemini's
    /// clean list replaces them.
    /// `photos[i]` is which photo `seen[i]` came from. Two copies of one album side by side in the
    /// same photo are two rows; the same album in two photos is taken as one item photographed twice.
    public func checkSeen(_ seen: [SeenItem], photos: [Int] = [], ocr: [SpineResult]) -> [SpineResult] {
        var results: [SpineResult] = []
        var claimed = Set<String>()
        var sightings: [String: [(photo: Int, box: Box?)]] = [:]
        // A long list from one photo (a shelf, a listing grid) sometimes names one record twice, with
        // a made-up spot the second time: copies count only where a photo holds a handful of items.
        var perPhoto: [Int: Int] = [:]
        for n in seen.indices { perPhoto[n < photos.count ? photos[n] : 0, default: 0] += 1 }
        for (n, item) in seen.enumerated() {
            let key = (item.artist + "|" + item.title).lowercased()
            let photo = n < photos.count ? photos[n] : 0
            let earlier = sightings[key] ?? []
            let anotherCopy = !earlier.isEmpty && perPhoto[photo, default: 0] <= 8 && earlier.allSatisfy { e in
                guard e.photo == photo, let a = e.box, let b = item.box else { return false }
                return a.intersection(b) < 0.3 * min(a.area, b.area)
            }
            guard earlier.isEmpty || anotherCopy else { continue }
            sightings[key, default: []].append((photo, item.box))
            var matches = match(text: [item.artist, item.title, item.catno].joined(separator: " "))
            // One spine is one album: keep the best match and other copies of that album only.
            if let best = matches.first {
                let album = (DisplayName.clean(best.artist) + "|" + best.title).lowercased()
                matches = matches.filter { (DisplayName.clean($0.artist) + "|" + $0.title).lowercased() == album }
            }
            if !item.barcode.isEmpty {
                matches += items.filter { i in i.catnos.contains { Norm.digits($0).count >= 8 && Norm.gtin($0) == Norm.gtin(item.barcode) } }
            }
            // The sticker names a colour she doesn't have this album in: not "you have it".
            var otherColour: [DiscogsItem]? = nil
            if VinylColour.isColour(item.colour) {
                let owned = matches.filter { $0.kind == .collection }
                if !owned.isEmpty, !owned.contains(where: { VinylColour.fit(item.colour, $0.formats) >= 0.5 }) {
                    otherColour = owned
                    matches = matches.filter { $0.kind == .wantlist }
                }
            }
            if anotherCopy {
                results.append(SpineResult(id: results.count, text: item.display, matches: matches, seen: item,
                                           ownedInOtherColour: otherColour))
                continue
            }
            let fresh = matches.filter { !claimed.contains($0.id) }
            fresh.forEach { claimed.insert($0.id) }
            if !matches.isEmpty && fresh.isEmpty { continue }      // the same album read twice
            results.append(SpineResult(id: results.count, text: item.display, matches: fresh, seen: item,
                                       ownedInOtherColour: otherColour))
        }
        // The phone's matches add spines Gemini missed, but not a second reading of a spine it did
        // see ("…yourself or someone like you" also matching Sylvester's "Someone Like You").
        let seenWords = seen.map { Set(Text.tokens($0.artist + " " + $0.title, dropStopwords: true)) }
        for r in ocr where !r.matches.isEmpty {
            let words = Text.tokens(r.text, dropStopwords: true)
            // Gemini already listed what's in the photo; a lone word the phone picked up (a track
            // title, a sticker) is more likely noise than a missed record.
            guard words.count >= 2 else { continue }
            let sameSpine = seenWords.contains { sw in
                !words.isEmpty && Double(words.filter { sw.contains($0) }.count) / Double(words.count) >= 0.5
            }
            if sameSpine { continue }
            // And the line must be about that record: a tracklist or another cover's text that merely
            // contains a title she owns ("…A World Of Our Own…") isn't her copy.
            if let best = r.matches.first {
                let name = Set(Text.tokens(best.artist + " " + best.title, dropStopwords: true))
                let content = words.filter { $0.count > 2 && !$0.contains(where: \.isNumber) }
                guard !content.isEmpty, content.filter(name.contains).count * 2 >= content.count else { continue }
            }
            let fresh = r.matches.filter { !claimed.contains($0.id) }
            guard !fresh.isEmpty else { continue }
            fresh.forEach { claimed.insert($0.id) }
            results.append(SpineResult(id: results.count, text: r.text, matches: fresh))
        }
        return results
    }

    /// Groups recognised text into spines (same band across the photo) and matches each one.
    /// Pass one array of lines per orientation tried (upright, rotated left, rotated right);
    /// each is grouped on its own, then duplicate spines are merged.
    public func checkSpines(_ orientations: [[TextLine]]) -> [SpineResult] {
        var results: [SpineResult] = []
        var seenTexts = Set<String>()
        for text in orientations.flatMap(SpineGrouper.group) {
            let key = Norm.key(text)
            guard key.count >= 4, !seenTexts.contains(key) else { continue }
            seenTexts.insert(key)
            results.append(SpineResult(id: results.count, text: text, matches: match(text: text)))
        }
        // A library item matched by several spines (e.g. the same spine read in two orientations):
        // keep it on the first spine and drop later spines that only repeat it.
        var claimed = Set<String>()
        var unique: [SpineResult] = []
        for r in results {
            if r.matches.isEmpty { unique.append(r); continue }
            let fresh = r.matches.filter { !claimed.contains($0.id) }
            guard !fresh.isEmpty else { continue }
            fresh.forEach { claimed.insert($0.id) }
            unique.append(SpineResult(id: r.id, text: r.text, matches: fresh))
        }
        // Unmatched text that's mostly words of an album matched on this shelf is a stray
        // fragment of that spine, not another item.
        let matchedWords = Set(unique.flatMap(\.matches).flatMap {
            Text.tokens($0.title, dropStopwords: true) + Text.artistTokens($0.artist)
        }.filter { $0.count >= 4 && !Text.generic.contains($0) })
        return unique.filter { r in
            guard r.matches.isEmpty else { return true }
            let words = Text.tokens(r.text, dropStopwords: true).filter { $0.count >= 4 && $0.contains(where: \.isLetter) }
            guard !words.isEmpty else { return true }
            let shared = words.filter { matchedWords.contains($0) }.count
            return Double(shared) / Double(words.count) < 0.5
        }
    }
}

/// Spines in a stack are bands: text on one spine shares (roughly) the same vertical centre.
public enum SpineGrouper {
    public static func group(_ lines: [TextLine]) -> [String] {
        let sorted = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.sorted { $0.midY < $1.midY }
        var bands: [[TextLine]] = []
        for line in sorted {
            if let last = bands.last, let ref = last.last,
               abs(line.midY - ref.midY) < 0.5 * max(line.height, ref.height) {
                bands[bands.count - 1].append(line)
            } else {
                bands.append([line])
            }
        }
        return bands.map { $0.sorted { $0.midX < $1.midX }.map(\.text).joined(separator: " ") }
    }
}

enum Text {
    static let stopwords: Set<String> = ["the", "a", "an", "and", "of", "cd", "disc", "lp", "stereo", "mono",
                                         "records", "recordings", "music", "vol", "volume", "remastered",
                                         "edition", "deluxe", "le", "la", "les", "der", "die", "das", "el"]

    /// Words common to many album titles; a title made of these alone proves nothing.
    static let generic: Set<String> = ["greatest", "hits", "best", "live", "collection", "anthology", "essential",
                                       "gold", "singles", "love", "songs", "christmas", "classics", "favourites",
                                       "favorites", "hits", "very", "ultimate", "complete", "album", "story",
                                       "years", "unplugged", "concert", "in", "at", "from", "to", "for", "my", "your"]

    static func tokens(_ s: String, dropStopwords: Bool) -> [String] {
        let folded = collapseInitialisms(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil))
            .replacingOccurrences(of: "&", with: " and ")
        let raw = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !$0.isEmpty }
        guard dropStopwords else { return raw }
        let kept = raw.filter { !stopwords.contains($0) }
        return kept.isEmpty ? raw : kept
    }

    /// "t.A.T.u." and "R.E.M." as one word ("tatu", "rem"), not a scatter of single letters that
    /// turn up in any garbled spine text.
    static func collapseInitialisms(_ s: String) -> String {
        s.split(separator: " ", omittingEmptySubsequences: false).map { word -> String in
            let parts = word.split(separator: ".", omittingEmptySubsequences: true)
            guard word.contains("."), parts.count >= 2, parts.allSatisfy({ $0.count == 1 && $0.first!.isLetter }) else {
                return String(word)
            }
            return parts.joined()
        }
        .joined(separator: " ")
    }

    /// Discogs disambiguates names with " (2)"; "Various" can't be matched on a spine. Single
    /// letters prove nothing, so they're left out unless that's all there is.
    static func artistTokens(_ artist: String) -> [String] {
        let cleaned = artist.replacingOccurrences(of: #"\s*\(\d+\)"#, with: "", options: .regularExpression)
        let t = tokens(cleaned, dropStopwords: true)
        let meaningful = t.filter { $0.count >= 2 || $0.contains { !$0.isASCII } }
        if t == ["various"] { return [] }
        return meaningful.isEmpty ? t : meaningful
    }

    /// Fraction of `needles` found in `haystack`, allowing one OCR error in longer words.
    static func coverage(_ needles: [String], in haystack: [String]) -> Double {
        guard !needles.isEmpty else { return 0 }
        let hay = Set(haystack)
        let found = needles.filter { n in
            hay.contains(n) || (n.count >= 5 && haystack.contains { abs($0.count - n.count) <= 1 && editDistance($0, n) <= 1 })
        }
        return Double(found.count) / Double(needles.count)
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }
}
