import Foundation

/// What the owner collects, built from her Discogs collection and wantlist. All on the phone.
public struct TasteProfile: Sendable {
    public struct Count: Sendable, Equatable {
        public let name: String
        public let count: Int
    }

    public let collectionSize: Int
    public let topArtists: [Count]
    public let topStyles: [Count]
    public let topLabels: [Count]
    /// Share of her vinyl that's coloured (0…1), and how many records that is.
    public let colouredShare: Double
    public let colouredCount: Int

    struct Artist: Sendable {
        let name: String
        let tokens: [String]
        let owned: Int
        let wanted: Int
    }
    private let artists: [Artist]
    private let labelCounts: [String: Count]        // keyed by Norm.key
    private let styleShare: [String: Double]        // style -> share of collection
    private let genreShare: [String: Double]

    /// Labels in nearly every collection; owning their records says little about taste.
    static let majorLabels: Set<String> = Set(["Columbia", "Epic", "EMI", "Virgin", "Atlantic", "Warner Bros. Records",
        "Warner Bros.", "Capitol Records", "RCA", "RCA Victor", "Polydor", "Island Records", "Mercury", "Geffen Records",
        "Sony Music", "Universal", "Parlophone", "Elektra", "Reprise Records", "A&M Records", "Interscope Records",
        "Arista", "MCA Records", "Decca", "Philips", "CBS", "Not On Label", "Sony BMG Music Entertainment",
        "Universal Music", "Warner Music", "Def Jam Recordings", "Chrysalis"].map(Norm.key))
    /// Names a major's regional arms start with: "Warner Music Australia", "Sony Music Entertainment
    /// Australia", "EMI Music Australia" said nothing about taste in a pick reason.
    static let majorRoots: [String] = ["warner", "sony", "universal", "emi", "bmg", "columbia", "atlantic", "virgin",
        "capitol", "polydor", "interscope", "geffen", "rca", "parlophone", "elektra", "reprise", "arista", "island",
        "mercury", "decca", "defjam", "epic", "cbs", "mca", "notonlabel"]
    static func isMajor(_ label: String) -> Bool {
        let key = Norm.key(label)
        let lower = key.lowercased()
        return majorLabels.contains(key) || majorRoots.contains { lower.hasPrefix($0) }
    }

    public init(_ items: [DiscogsItem]) {
        let owned = items.filter { $0.kind == .collection }
        collectionSize = owned.count
        let vinyl = owned.filter { $0.formats.contains("Vinyl") }
        colouredCount = vinyl.filter(\.isColouredVinyl).count
        colouredShare = vinyl.count >= 10 ? Double(colouredCount) / Double(vinyl.count) : 0

        var artistOwned: [String: (String, Int, Int)] = [:]
        for item in items {
            for name in item.artist.components(separatedBy: ", ") {
                let tokens = Text.artistTokens(name)
                guard !tokens.isEmpty else { continue }
                let key = tokens.joined(separator: " ")
                let display = name.replacingOccurrences(of: #"\s*\(\d+\)"#, with: "", options: .regularExpression)
                var entry = artistOwned[key] ?? (display, 0, 0)
                if item.kind == .collection { entry.1 += 1 } else { entry.2 += 1 }
                artistOwned[key] = entry
            }
        }
        artists = artistOwned.map { key, v in Artist(name: v.0, tokens: key.split(separator: " ").map(String.init), owned: v.1, wanted: v.2) }
            .sorted { $0.tokens.joined().count > $1.tokens.joined().count }   // longest names first
        topArtists = artists.filter { $0.owned > 0 }
            .sorted { $0.owned != $1.owned ? $0.owned > $1.owned : $0.name < $1.name }
            .prefix(40).map { Count(name: $0.name, count: $0.owned) }

        var labels: [String: Count] = [:]
        for item in owned {
            for label in Set(item.labels) {
                let key = Norm.key(label)
                guard key.count >= 3, !Self.isMajor(label) else { continue }
                labels[key] = Count(name: label, count: (labels[key]?.count ?? 0) + 1)
            }
        }
        labelCounts = labels
        topLabels = labels.values.filter { $0.count >= 2 }.sorted { $0.count > $1.count }.prefix(15).map { $0 }

        func shares(_ values: (DiscogsItem) -> [String]) -> ([String: Double], [Count]) {
            var counts: [String: Int] = [:]
            for item in owned { for v in Set(values(item)) { counts[v, default: 0] += 1 } }
            let total = Double(max(owned.count, 1))
            let top = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(20).map { Count(name: $0.key, count: $0.value) }
            return (counts.mapValues { Double($0) / total }, top)
        }
        (styleShare, topStyles) = shares(\.styles)
        genreShare = shares(\.genres).0
    }

    /// An artist she owns (or wants) whose whole name appears in the text.
    static let placeholderArtists: Set<String> = ["unknown artist", "various", "various artists", "unknown", "no artist"]

    public func knownArtist(in text: String) -> (name: String, owned: Int, wanted: Int)? {
        let spine = Text.tokens(text, dropStopwords: false)
        guard !spine.isEmpty else { return nil }
        let words = Set(spine)
        for a in artists {
            // Very short names ("Yes", "Low", "X") match too much stray text, and placeholders
            // ("Unknown Artist", "Various") aren't a taste.
            guard a.tokens.joined().count >= 5 || a.tokens.count >= 2 else { continue }
            guard !Self.placeholderArtists.contains(a.tokens.joined(separator: " ")) else { continue }
            // Whole words only: near-misses gave "Sing" → Sting, "Busters" → Guster, "Price" → Prince.
            if a.tokens.allSatisfy(words.contains) { return (a.name, a.owned, a.wanted) }
        }
        return nil
    }

    /// The independent label she collects most, among these.
    public func favouriteLabel(among labels: [String]) -> Count? {
        labels.compactMap { labelCounts[Norm.key($0)] }.filter { $0.count >= 3 }.max { $0.count < $1.count }
    }

    /// How much of her collection shares these styles (or, failing that, genres), 0…1, with the matching names.
    public func affinity(styles: [String], genres: [String]) -> (share: Double, matched: [String]) {
        let matchedStyles = Set(styles).compactMap { s in styleShare[s].map { (s, $0) } }
            .filter { $0.1 >= 0.03 }.sorted { $0.1 > $1.1 }
        if !matchedStyles.isEmpty {
            return (min(1, matchedStyles.map(\.1).reduce(0, +)), matchedStyles.map(\.0))
        }
        let matchedGenres = Set(genres).compactMap { g in genreShare[g].map { (g, $0) } }.sorted { $0.1 > $1.1 }
        return ((matchedGenres.first?.1 ?? 0) * 0.4, matchedGenres.prefix(1).map(\.0))
    }

    public func styleShare(_ style: String) -> Double { styleShare[style] ?? 0 }

    /// Compact text summary for the optional Claude pick.
    public func summary() -> String {
        func list(_ c: [Count], percent: Bool = false) -> String {
            c.map { percent ? "\($0.name) (\(Int((Double($0.count) / Double(max(collectionSize, 1)) * 100).rounded()))%)" : "\($0.name) (\($0.count))" }
                .joined(separator: ", ")
        }
        return """
        Collection size: \(collectionSize)
        Most-collected artists: \(list(topArtists))
        Most-collected styles: \(list(topStyles, percent: true))
        Favourite independent labels: \(list(topLabels))
        """
    }
}

/// Why an unknown spine on the shelf might interest her.
public struct ShelfFinding: Identifiable, Sendable, Equatable, Codable {
    public let id: Int                  // SpineResult.id
    public let spineText: String
    /// The Discogs release the spine text most likely refers to, if a lookup found one.
    public var release: Candidate?
    public var lookedUp = false
    /// Set when the lookup shows she already owns or wants this album (the spine text alone didn't match).
    public var ownership: Ownership = .notOwned
    public var score: Double = 0
    public var reasons: [String] = []
    public var collectible = false
    public var claudeReason: String?
    /// False when the album is known but not which pressing: nothing printed on what was photographed
    /// (catalogue number, barcode) pins the release down, so the year and price are one pressing's.
    public var pressingConfirmed: Bool?
    /// The vinyl colour of `release`, when a sticker named it and Discogs has that colour.
    public var colour: String?
    /// Her copies of this album, when the photo shows a colour she doesn't have it in.
    public var ownedInOtherColour: [DiscogsItem]?
    /// A pick only because it's in genres she collects a lot of, with nothing more specific.
    /// Shown under the stronger picks as a maybe, not left out: she bought one of these.
    public var genreOnly: Bool?
    public var isMaybe: Bool { genreOnly == true && claudeReason == nil }

    /// A real release she doesn't have that suits her (or Claude picked it).
    public var isWorthALook: Bool { (release != nil && score >= Recommender.threshold) || claudeReason != nil }
    /// Taste matched (an artist she collects) but Discogs couldn't say which album.
    public var isArtistHint: Bool { release == nil && claudeReason == nil && score >= Recommender.threshold }
}

public enum Recommender {
    public static let threshold: Double = 25
    /// Roles printed beside names, not part of them.
    static let roleWords: Set<String> = ["conductor", "cond", "soloist", "piano", "violin", "soprano", "tenor"]

    /// Scores a spine she doesn't own. `release` is the Discogs match, if one was looked up.
    /// `seenArtist`: the artist Gemini read off the cover ("" when none was printed), so a title
    /// like "Moog Plays The Beatles" isn't taken for a Beatles record.
    /// She picked the right record for a row ("Not this one?"): the row becomes that release, with
    /// its ownership and taste worked out again. Her choice pins the album, not the pressing.
    public static func corrected(_ f: ShelfFinding, to release: Candidate, index: LibraryIndex, profile: TasteProfile) -> ShelfFinding {
        var out = ShelfFinding(id: f.id, spineText: f.spineText, release: release)
        out.lookedUp = true
        out.ownership = index.ownership(of: [release])
        out.pressingConfirmed = false
        if out.ownership == .notOwned {
            score(&out, profile: profile, seenArtist: release.title.components(separatedBy: " - ").first)
        }
        return out
    }

    public static func score(_ f: inout ShelfFinding, profile: TasteProfile, seenArtist: String? = nil) {
        var score = 0.0
        var genrePoints = 0.0
        var reasons: [String] = []
        // She has the album, but this is a colour she doesn't have: the strongest reason of all.
        if let owned = f.ownedInOtherColour, !owned.isEmpty {
            score += 60
            reasons.append(VinylColour.upgradeReason(owned: owned, this: f.colour))
        }
        // With a Discogs match, only its artist counts: "Moog Plays The Beatles" by Marty Gold
        // isn't a Beatles record.
        let artistText = f.release?.title.components(separatedBy: " - ").first ?? seenArtist ?? f.spineText

        if let a = profile.knownArtist(in: artistText) {
            if a.owned > 0 {
                score += min(45, 20 + 5 * Double(a.owned))
                reasons.append("You have \(a.owned) \(a.owned == 1 ? "release" : "releases") by \(a.name)")
            } else if a.wanted > 0 {
                score += 25
                reasons.append("\(a.name) is on your wantlist")
            }
        }
        if let r = f.release {
            if let label = profile.favouriteLabel(among: r.labels) {
                score += min(20, 2 * Double(label.count))
                reasons.append("You have \(label.count) releases on \(label.name)")
            }
            let (share, matched) = profile.affinity(styles: r.styles, genres: r.genres)
            if share > 0, !matched.isEmpty {
                genrePoints = min(30, share * 100)
                score += genrePoints
                if share >= 0.05 {
                    reasons.append("Your taste: \(matched.prefix(2).joined(separator: ", ")) (\(Int((share * 100).rounded()))% of your collection)")
                }
            }
            if f.ownedInOtherColour == nil, VinylColour.isColoured(r.formats), profile.colouredShare >= 0.1 {
                score += min(20, profile.colouredShare * 50)
                reasons.append("Coloured vinyl, like \(Int((profile.colouredShare * 100).rounded()))% of your records")
            }
            if let want = r.want, let have = r.have, want >= 300, Double(want) >= Double(have) * 0.8 {
                f.collectible = true
                score += 10
                reasons.append("Collectors want it: \(want) want / \(have) have")
            }
        }
        f.score = score
        f.reasons = reasons
        f.genreOnly = score >= threshold && score - genrePoints < threshold
    }

    /// Splits "name = romanised name". Gemini is asked to use " = " only for one name printed in two
    /// scripts, but has used it to join a conductor and orchestra ("Leopold Stokowski (Conductor) =
    /// Los Angeles Philharmonic Orchestra"), which made the orchestra alone enough to match. So it only
    /// counts as a romanisation when the first part isn't in Latin letters; otherwise both are names.
    static func nameParts(_ text: String) -> (main: String, roman: String?) {
        let parts = text.components(separatedBy: " = ")
        guard parts.count > 1 else { return (text, nil) }
        let latin = parts[0].unicodeScalars.filter { CharacterSet.letters.contains($0) }
            .allSatisfy { $0.value < 0x250 }
        return latin ? (parts.joined(separator: ", "), nil) : (parts[0], parts.dropFirst().joined(separator: " = "))
    }

    /// A conductor named on the cover: "Leopold Stokowski (Conductor)", "conducted by Zubin Mehta".
    /// Returns the surname. The same orchestra under another conductor is a different recording.
    static func conductor(in artist: String) -> String? {
        let patterns = [#"([\p{L}.'’ -]+?)\s*\((?:conductor|cond\.?|dirigent|direction)\)"#,
                        #"(?:conducted by|conductor:?|cond\.)\s+([\p{L}.'’ -]+)"#]
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]),
                  let m = re.firstMatch(in: artist, range: NSRange(artist.startIndex..., in: artist)),
                  let r = Range(m.range(at: 1), in: artist) else { continue }
            let name = String(artist[r]).components(separatedBy: CharacterSet(charactersIn: ",&;/")).last ?? ""
            if let surname = Text.tokens(name, dropStopwords: true).last(where: { $0.count >= 3 }) { return surname }
        }
        return nil
    }

    /// Does a Discogs search hit plausibly correspond to the spine text? (Free-text search is loose.)
    /// The artist must be on the spine, and so must the album: an artist-only read ("ALICE COOPER")
    /// mustn't be taken as whichever Alice Cooper album Discogs lists first. Spines are often read
    /// cut short ("Supposed For"), so one distinctive title word is enough.
    /// "Volume Two", "Vol. 2", "Vol II" → 2. Part of the title that tells two releases apart.
    static func volume(in text: String) -> Int? {
        let words = Text.tokens(text, dropStopwords: false)
        let names = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
                     "i": 1, "ii": 2, "iii": 3, "iv": 4, "v": 5, "vi": 6]
        for (i, w) in words.enumerated() where (w == "vol" || w == "volume" || w == "part" || w == "pt") && i + 1 < words.count {
            let next = words[i + 1]
            if let n = Int(next) { return n }
            if let n = names[next] { return n }
        }
        return nil
    }

    /// Both say which volume, and they differ: a different release.
    static func sameVolume(_ a: String, _ b: String) -> Bool {
        guard let x = volume(in: a), let y = volume(in: b) else { return true }
        return x == y
    }

    public static func plausible(_ c: Candidate, for spineText: String) -> Bool {
        guard sameVolume(c.title, spineText) else { return false }
        let spine = Text.tokens(spineText, dropStopwords: false)
        let parts = c.title.components(separatedBy: " - ")
        let artistPart = parts.count > 1 ? parts[0] : ""
        let titlePart = parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : c.title
        let artist = Text.artistTokens(artistPart)
        let title = Text.tokens(titlePart, dropStopwords: true)
        guard !title.isEmpty else { return false }

        let artistOK = artist.isEmpty || Text.coverage(artist, in: spine) >= 0.5
        guard artistOK else { return false }
        let titleOnly = title.filter { !artist.contains($0) }
        if titleOnly.isEmpty {
            // Self-titled ("Anastacia - Anastacia"): the name on the spine is the title.
            return !artist.isEmpty || Text.coverage(title, in: spine) >= 0.75
        }
        let distinctiveHit = titleOnly.contains { w in
            w.count >= 4 && !Text.generic.contains(w) && Text.coverage([w], in: spine) == 1
        }
        let matchedChars = (artist + titleOnly).filter { Text.coverage([$0], in: spine) == 1 }.joined().count
        return (distinctiveHit || Text.coverage(titleOnly, in: spine) >= 0.5) && matchedChars >= 6
    }

    /// Discogs queries for one spine, best first: the cleaned text, then without its last word
    /// (spines are often read cut off), then its first few words (two spines read as one line).
    /// A Discogs result for an item whose artist and title Gemini read: most of the title's words,
    /// and the artist's when given, must be in the result (works for any script).
    public static func plausible(_ c: Candidate, seen: SeenItem) -> Bool {
        guard sameVolume(c.title, seen.title) else { return false }
        let parts = c.title.components(separatedBy: " - ")
        let resultArtist = Text.tokens(parts.count > 1 ? parts[0] : "", dropStopwords: false)
        let resultTitle = Text.tokens(parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : c.title, dropStopwords: false)
        let all = resultArtist + resultTitle
        let names = nameParts(seen.artist)
        let artist = Text.artistTokens(names.main).filter { !Self.roleWords.contains($0) }
        let title = Text.tokens(nameParts(seen.title).main, dropStopwords: true)
        let romanArtist = names.roman.map { Text.artistTokens($0) } ?? []
        // Same orchestra, different conductor: a different recording of the piece.
        if let conductor = conductor(in: seen.artist), Text.coverage([conductor], in: all) < 1 { return false }
        // "Billy Field" isn't "Billy Joel": a one- or two-word name must match in full.
        let need = artist.count <= 2 ? 1.0 : 0.67
        let compilation = artist.isEmpty || Set(artist).isSubset(of: ["various", "artists"])
        let resultIsCompilation = resultArtist.isEmpty || Set(resultArtist).isSubset(of: ["various", "artists"])
        let artistOK: Bool
        if compilation {
            // No artist on the cover ("Swinging Stars", "Top Of The Pops"): a compilation, not a
            // band's album that happens to share the name.
            // A long, specific title all on the cover ("Moog Plays The Beatles") is still that record.
            let specific = Set(resultTitle.filter { !Text.stopwords.contains($0) && !Text.generic.contains($0) && $0.count >= 3 })
            // And the cover's own title words must all be in it: "Honky Tonk Piano Time" isn't
            // Knuckles O'Toole's "Honky Tonk Piano".
            let printedSpecific = title.filter { !Text.generic.contains($0) && $0.count >= 3 }
            artistOK = resultIsCompilation || Text.coverage(resultArtist, in: title) >= 0.5
                || (specific.count >= 3 && specific.isSubset(of: Set(title))
                    && Set(printedSpecific).isSubset(of: Set(resultTitle)))
        } else {
            artistOK = Text.coverage(artist, in: all) >= need
                || (!romanArtist.isEmpty && Text.coverage(romanArtist, in: all) >= need)
        }
        // No title read: only a self-titled album by that same artist will do. "Eurythmics" alone
        // matched "ShinyGrey - Why vs. Eurythmics", a remix 12" with the band in its title.
        if title.isEmpty, !compilation {
            let resultMain = Text.tokens(Self.withoutBrackets(parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : c.title),
                                         dropStopwords: true)
            guard Text.coverage(artist, in: resultArtist) >= need, !resultMain.isEmpty,
                  Text.coverage(resultMain, in: artist) >= 1 else { return false }
        }
        let titleOK = title.isEmpty ? Text.coverage(artist, in: resultTitle) >= 0.5 : Text.coverage(title, in: resultTitle) >= 0.5
        // And the other way: most of the result's title must be on the cover ("The Mersey Sound" isn't
        // "Mersey Beat '62-'64 (The Sound Of Liverpool)"). Generic words and numbers don't count.
        let printed = Set(title + artist)
        // A subtitle in brackets ("Actual Life (April 14 - December 17 2020)", "Gold (Greatest Hits)")
        // is often left off the front, so it isn't held against the match.
        let mainTitle = Text.tokens(Self.withoutBrackets(parts.count > 1 ? parts.dropFirst().joined(separator: " - ") : c.title),
                                    dropStopwords: false)
        let distinctive = mainTitle.filter {
            !Text.stopwords.contains($0) && !Text.generic.contains($0) && !$0.contains(where: \.isNumber) && $0.count >= 2
                && !["ii", "iii", "iv", "vi"].contains($0)
        }
        let covered = distinctive.filter { w in printed.contains(w) || printed.contains { $0.count >= 5 && Text.editDistance($0, w) <= 1 } }.count
        // Or the cover's title is the end of a longer one, in order ("Flower Boy" of "Scum Fuck Flower Boy").
        let printedRun = Text.tokens(seen.title.components(separatedBy: " = ").first ?? seen.title, dropStopwords: false)
        let tail = printedRun.count >= 2 && mainTitle.count >= printedRun.count
            && Array(mainTitle.suffix(printedRun.count)) == printedRun
        let reverseOK = distinctive.isEmpty || title.isEmpty || covered * 2 > distinctive.count || tail
        // Words that make it a different record when they're not on the cover.
        let telling: Set<String> = ["christmas", "live", "remix", "remixes", "instrumental", "karaoke", "acoustic", "unplugged"]
        // A subtitle that just restates the band ("Alchemy - Dire Straits Live") doesn't need to be
        // on the cover: a cassette spine reads "Alchemy" alone.
        var tellingSource = resultTitle
        if parts.count > 2, !resultArtist.isEmpty,
           Text.coverage(resultArtist.filter { !Text.stopwords.contains($0) },
                         in: Text.tokens(parts.dropFirst(2).joined(separator: " - "), dropStopwords: false)) >= 1 {
            tellingSource = Text.tokens(parts[1], dropStopwords: false)
        }
        let tellingOK = tellingSource.allSatisfy { !telling.contains($0) || printed.contains($0) }
        return artistOK && titleOK && reverseOK && tellingOK
    }

    /// The title with anything in brackets taken out.
    static func withoutBrackets(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
    }

    static func isAlbum(_ c: Candidate) -> Bool {
        let f = c.formats.map { $0.lowercased() }
        return f.contains("lp") || f.contains("album") || f.contains("cd") || f.contains("cassette")
            || !(f.contains("7\"") || f.contains("single") || f.contains("45 rpm"))
    }

    /// Discogs searches for an item Gemini read. With the format known (a CD on the shelf), each
    /// search is first made for that format, then without it in case Discogs files it differently.
    /// Does what's printed on the item (its catalogue number or barcode) name this exact release?
    public static func pinsPressing(_ seen: SeenItem, _ c: Candidate) -> Bool {
        let code = Norm.key(seen.catno)
        if code.count >= 4, Norm.digits(seen.catno).count >= 4,
           c.catnos.contains(where: { let k = Norm.key($0); return k.contains(code) || (k.count >= 4 && code.contains(k)) }) {
            return true
        }
        let bar = Norm.digits(seen.barcode)
        return bar.count >= 8 && c.identifiers.contains { Norm.digits($0).count >= 8 && Norm.gtin($0) == Norm.gtin(bar) }
    }

    public static func lookupQueries(seen: SeenItem) -> [[String: String]] {
        let base = lookupQueriesAnyFormat(seen: seen)
        guard let format = seen.discogsFormat else { return base }
        return base.map { $0.merging(["format": format]) { a, _ in a } } + base
    }

    static func lookupQueriesAnyFormat(seen: SeenItem) -> [[String: String]] {
        var out: [[String: String]] = []
        let catno = seen.catno.trimmingCharacters(in: .whitespaces)
        if Norm.key(catno).count >= 4, Norm.digits(catno).count >= 2 { out.append(["catno": catno]) }
        // "Various" isn't a word on the record: a budget LP read as Various turned out to be one
        // pianist's album, which a search including "Various" never finds.
        let placeholder = TasteProfile.placeholderArtists.contains(seen.artist.lowercased().trimmingCharacters(in: .whitespaces))
        let a = nameParts(placeholder ? "" : seen.artist), t = nameParts(seen.title)
        let artist = [a.main.replacingOccurrences(of: #"\s*\((?:conductor|cond\.?)\)"#, with: "", options: [.regularExpression, .caseInsensitive])]
            + (a.roman.map { [$0] } ?? [])
        let title = [t.main] + (t.roman.map { [$0] } ?? [])
        out.append(["q": [artist[0], title[0]].filter { !$0.isEmpty }.joined(separator: " ")])
        if artist.count > 1 || title.count > 1 {
            out.append(["q": [artist.last!, title.last!].filter { !$0.isEmpty }.joined(separator: " ")])
        }
        return out
    }

    public static func lookupQueries(_ spineText: String) -> [String] {
        var words: [String] = []
        for raw in spineText.split(whereSeparator: { $0.isWhitespace }) {
            let w = String(raw).trimmingCharacters(in: .punctuationCharacters)
            let letters = w.filter(\.isLetter).count, digits = w.filter(\.isNumber).count
            // Catalogue numbers, barcodes and misread junk ("857384607ÍíŘ") don't help a text search.
            // Web addresses and label codes ("warner.esp") aren't part of the name.
            guard letters >= 2, digits == 0, !w.contains(".") else { continue }
            if !words.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }) { words.append(w) }
        }
        var out: [String] = []
        func add(_ ws: ArraySlice<String>) {
            let q = ws.joined(separator: " ")
            if q.filter(\.isLetter).count >= 6, !out.contains(q) { out.append(q) }
        }
        add(words.prefix(8))
        if words.count >= 3 { add(words.dropLast().prefix(8)) }
        if words.count >= 5 { add(words.prefix(4)) }
        if words.count >= 4 { add(words.prefix(3)) }
        return Array(out.prefix(4))
    }
}

/// Looks up the spines she doesn't own on Discogs (free, ~1 request each, rate-limited to
/// 60 a minute) and scores them against her taste. Spines with an offline signal go first.
public actor ShelfAdvisor {
    private let discogs: DiscogsSearching
    private let index: LibraryIndex
    private let profile: TasteProfile

    public init(discogs: DiscogsSearching, index: LibraryIndex, profile: TasteProfile) {
        self.discogs = discogs; self.index = index; self.profile = profile
    }

    /// Offline scores straight away, then refined as lookups complete. `onUpdate` gets the full list each time.
    /// The pressing of `hit`'s album in the colour read off the sticker: from the search results if
    /// one fits, else from the album's list of vinyl pressings (one more request). `only`: no other
    /// pressing has that colour, so it's this exact release.
    func colourVariant(_ colour: VinylColour.Seen, of hit: Candidate, among fits: [Candidate]) async -> (release: Candidate, only: Bool)? {
        func best(_ list: [Candidate]) -> (Candidate, Bool)? {
            let scored = list.map { ($0, VinylColour.fit(colour, $0.formats)) }.filter { $0.1 >= 0.5 }
            guard let top = scored.max(by: { $0.1 < $1.1 }) else { return nil }
            return (top.0, scored.filter { $0.1 == top.1 }.count == 1)
        }
        var found = best(fits)
        if found == nil || found?.1 == false, let master = hit.masterId {
            let artist = hit.title.components(separatedBy: " - ").first ?? ""
            if let versions = try? await discogs.masterVersions(master, artist: artist), let v = best(versions) {
                // The versions list is brief: keep what the search said about the album.
                var release = v.0
                release.genres = hit.genres; release.styles = hit.styles
                found = (release, v.1)
            }
        }
        return found.map { (release: $0.0, only: $0.1) }
    }

    public func advise(_ spines: [SpineResult], maxLookups: Int = 40,
                       onUpdate: @escaping @Sendable ([ShelfFinding]) -> Void) async -> [ShelfFinding] {
        // The same spine is often read twice, once cut short ("Suppo" and "Supposed For"): keep the longer.
        let unmatched = spines.filter { $0.matches.isEmpty }
        let keys = unmatched.map { Norm.key($0.text) }
        let kept = unmatched.enumerated().filter { i, _ in
            !keys.enumerated().contains { j, other in
                j != i && other.count > keys[i].count && keys[i].count >= 4 && other.contains(keys[i])
            }
        }.map(\.element)
        var findings = kept.map { s -> ShelfFinding in
            var f = ShelfFinding(id: s.id, spineText: s.text)
            Recommender.score(&f, profile: profile, seenArtist: s.seen?.artist)
            return f
        }
        onUpdate(findings)

        let seenBy = Dictionary(spines.compactMap { s in s.seen.map { (s.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let spineBy = Dictionary(spines.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let order = findings.indices
            .filter { seenBy[findings[$0].id] != nil || Text.tokens(findings[$0].spineText, dropStopwords: true).joined().count >= 6 }
            .sorted { findings[$0].score != findings[$1].score ? findings[$0].score > findings[$1].score : $0 < $1 }
        // Everything Gemini named gets looked up (a listing can show 90 records, every one readable);
        // the phone's own scraps share a smaller budget.
        let scraps = Set(order.filter { seenBy[findings[$0].id] == nil }.prefix(maxLookups))
        var calls = 0
        for i in order where seenBy[findings[i].id] != nil || scraps.contains(i) {
            if Task.isCancelled { break }
            findings[i].lookedUp = true
            if let seen = seenBy[findings[i].id] {
                // Gemini read it: search by what's printed, and accept only results that fit it.
                for params in Recommender.lookupQueries(seen: seen) {
                    var query = params
                    query["per_page"] = "5"
                    // One failed search (Discogs busy) shouldn't mark the record "not found": try the next.
                    guard let hits = try? await discogs.searchCandidates(query) else { continue }
                    // A cover in a photo is far more often the album than a 7" single of its title song.
                    let fits = hits.filter { Recommender.plausible($0, seen: seen) }
                    if var hit = fits.first(where: Recommender.isAlbum) ?? fits.first {
                        var pinned = Recommender.pinsPressing(seen, hit)
                        // A sticker names the colour: find that colour among the album's pressings.
                        if !pinned, VinylColour.isColour(seen.colour) {
                            if let variant = await colourVariant(seen.colour, of: hit, among: fits) {
                                hit = variant.release
                                pinned = variant.only
                                findings[i].colour = VinylColour.name(of: hit.formats)
                            }
                        }
                        findings[i].release = hit
                        findings[i].pressingConfirmed = pinned
                        findings[i].ownership = index.ownership(of: [hit])
                        if let owned = spineBy[findings[i].id]?.ownedInOtherColour {
                            // Unless she turns out to have this very release, it's one to look at.
                            if case .ownExact = findings[i].ownership {} else {
                                findings[i].ownership = .notOwned
                                findings[i].ownedInOtherColour = owned
                            }
                        }
                        break
                    }
                    if Task.isCancelled { break }
                }
                // Not found on Discogs: she still has the album, in another colour.
                if findings[i].release == nil, let owned = spineBy[findings[i].id]?.ownedInOtherColour {
                    findings[i].ownership = .ownAlbum(owned)
                }
                Recommender.score(&findings[i], profile: profile, seenArtist: seen.artist)
                onUpdate(findings)
                continue
            }
            // Fallback queries only while there's budget (Discogs allows 60 requests a minute).
            for q in Recommender.lookupQueries(findings[i].spineText) where calls < maxLookups * 2 {
                calls += 1
                guard let hits = try? await discogs.searchCandidates(["q": q, "per_page": "5"]) else { break }
                if let hit = hits.first(where: { Recommender.plausible($0, for: findings[i].spineText) }) {
                    findings[i].release = hit
                    findings[i].ownership = index.ownership(of: [hit])
                    break
                }
                if Task.isCancelled { break }
            }
            Recommender.score(&findings[i], profile: profile)
            onUpdate(findings)
        }
        return findings
    }
}
