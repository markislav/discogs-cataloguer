import Foundation

// MARK: - Tracklists and sides

/// One track of a release, from Discogs' tracklist.
public struct Track: Sendable, Hashable, Codable {
    public let position: String
    public let title: String
    /// Length in seconds, when Discogs has it.
    public let seconds: Int?
    public init(position: String, title: String, seconds: Int?) {
        self.position = position; self.title = title; self.seconds = seconds
    }
    /// "A" for A1, "B" for B2a; "Disc 2" for 2-3 on a CD; "" when there's only one side.
    public var side: String { Tracklist.side(of: position) }
}

/// One side of a record (or the whole of a CD), in order.
public struct Side: Sendable, Hashable {
    public let name: String
    public let tracks: [Track]
    /// Nil when any track is missing its length: a countdown would be wrong.
    public var seconds: Int? {
        let lengths = tracks.map(\.seconds)
        guard !lengths.isEmpty, lengths.allSatisfy({ $0 != nil }) else { return nil }
        return lengths.compactMap { $0 }.reduce(0, +)
    }
    /// "Side A", "Disc 2", or "" for a single-sided release.
    public var label: String { name.isEmpty || name.hasPrefix("Disc") ? name : "Side \(name)" }

    /// The track playing `elapsed` seconds into the side, and how far into it.
    public func track(at elapsed: Int) -> (index: Int, into: Int)? {
        var start = 0
        for (i, t) in tracks.enumerated() {
            guard let s = t.seconds else { return nil }
            if elapsed < start + s { return (i, elapsed - start) }
            start += s
        }
        return nil
    }
    /// Seconds from the start of the side to the start of track `index`.
    public func start(of index: Int) -> Int? {
        let before = tracks.prefix(index).map(\.seconds)
        guard before.allSatisfy({ $0 != nil }) else { return nil }
        return before.compactMap { $0 }.reduce(0, +)
    }
}

public enum Tracklist {
    /// The playable tracks of a raw Discogs release (headings skipped, index tracks opened up).
    public static func parse(_ release: JSONValue) -> [Track] {
        (release["tracklist"]?.array ?? []).flatMap { t -> [Track] in
            switch t["type_"]?.string ?? "track" {
            case "track": return [track(t)].compactMap { $0 }
            case "index": return (t["sub_tracks"]?.array ?? []).compactMap(track)
            default: return []
            }
        }
    }

    static func track(_ t: JSONValue) -> Track? {
        let title = t["title"]?.string ?? ""
        guard !title.isEmpty else { return nil }
        return Track(position: t["position"]?.string ?? "", title: title, seconds: seconds(t["duration"]?.string ?? ""))
    }

    /// "4:02" → 242, "1:02:03" → 3723, "" → nil.
    public static func seconds(_ s: String) -> Int? {
        let parts = s.trimmingCharacters(in: .whitespaces).split(separator: ":").map { Int($0) }
        guard !parts.isEmpty, parts.count <= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        let total = parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
        return total > 0 ? total : nil
    }

    public static func side(of position: String) -> String {
        let p = position.trimmingCharacters(in: .whitespaces).uppercased()
        let letters = p.prefix { $0.isLetter }
        if !letters.isEmpty, letters.count <= 2, letters != "CD", letters != "DVD" { return String(letters.prefix(1)) }
        // "2-3" or "CD2-3": a disc and its track.
        if let dash = p.firstIndex(of: "-") {
            let disc = p[..<dash].filter(\.isNumber)
            if !disc.isEmpty { return "Disc \(disc)" }
        }
        return ""
    }

    /// The release's sides, in the order they first appear.
    public static func sides(_ tracks: [Track]) -> [Side] {
        var order: [String] = []
        var bySide: [String: [Track]] = [:]
        for t in tracks {
            if bySide[t.side] == nil { order.append(t.side) }
            bySide[t.side, default: []].append(t)
        }
        return order.map { Side(name: $0, tracks: bySide[$0]!) }
    }
}

// MARK: - The listening log

/// One spin of a record: the sides heard back to back.
public struct Play: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public let releaseId: Int
    public let started: Date
    /// When the last side ended (or was stopped).
    public var ended: Date
    public var sides: [String]
    /// Listening time credited, in seconds.
    public var seconds: Int
    /// True when the microphone heard it, false when she tapped it.
    public var heard: Bool?

    public init(id: UUID = UUID(), releaseId: Int, started: Date, ended: Date, sides: [String], seconds: Int, heard: Bool? = nil) {
        self.id = id; self.releaseId = releaseId; self.started = started; self.ended = ended
        self.sides = sides; self.seconds = seconds; self.heard = heard
    }
}

public enum PlayLog {
    /// Back-to-back sides of the same record within this gap are one spin.
    public static let sameSpinGap: TimeInterval = 30 * 60
    /// The most one side can count for, so a forgotten "playing" doesn't add a whole night.
    public static let longestSide = 40 * 60

    /// The log with a side added: joined to the last spin when it's the same record and soon after.
    public static func adding(releaseId: Int, side: String, started: Date, ended: Date, heard: Bool = false,
                              to plays: [Play]) -> [Play] {
        let seconds = max(0, min(Int(ended.timeIntervalSince(started)), longestSide))
        var log = plays
        if var last = log.last, last.releaseId == releaseId, started.timeIntervalSince(last.ended) <= sameSpinGap {
            if last.sides.last != side { last.sides.append(side) }
            last.seconds += seconds
            last.ended = max(last.ended, ended)
            if heard { last.heard = true }
            log[log.count - 1] = last
        } else {
            log.append(Play(releaseId: releaseId, started: started, ended: ended, sides: [side], seconds: seconds, heard: heard ? true : nil))
        }
        return log
    }
}

/// What the log says about her listening: hours, most played, and the records still waiting.
public struct ListeningStats: Sendable {
    public struct Count: Sendable, Identifiable {
        public let item: DiscogsItem
        public let plays: Int
        public var id: Int { item.releaseId }
    }
    public let minutesThisMonth: Int
    public let minutesThisYear: Int
    public let minutesAllTime: Int
    public let spinsThisMonth: Int
    public let recordsThisMonth: Int
    /// All time, most first.
    public let mostPlayed: [Count]
    public let mostPlayedThisMonth: [Count]
    /// Owned records never played since the log began, longest owned first.
    public let neverPlayed: [DiscogsItem]
    /// Minutes of play since the stylus was last cleaned (all time when never).
    public let stylusMinutes: Int
    /// Minutes played on each of the last 30 days, oldest first.
    public let lastThirtyDays: [Int]

    public init(plays: [Play], items: [DiscogsItem], stylusCleaned: Date? = nil, now: Date = .now,
                calendar: Calendar = .current) {
        var seen = Set<Int>()
        let owned = items.filter { $0.kind == .collection && seen.insert($0.releaseId).inserted }
        let byId = Dictionary(owned.map { ($0.releaseId, $0) }, uniquingKeysWith: { a, _ in a })
        let month = plays.filter { calendar.isDate($0.started, equalTo: now, toGranularity: .month) }
        let year = plays.filter { calendar.isDate($0.started, equalTo: now, toGranularity: .year) }
        minutesThisMonth = month.map(\.seconds).reduce(0, +) / 60
        minutesThisYear = year.map(\.seconds).reduce(0, +) / 60
        minutesAllTime = plays.map(\.seconds).reduce(0, +) / 60
        spinsThisMonth = month.count
        recordsThisMonth = Set(month.map(\.releaseId)).count

        func ranked(_ list: [Play]) -> [Count] {
            let counts = Dictionary(grouping: list, by: \.releaseId).mapValues(\.count)
            let lastPlayed = Dictionary(grouping: list, by: \.releaseId).mapValues { $0.map(\.started).max()! }
            return counts.compactMap { id, n in byId[id].map { Count(item: $0, plays: n) } }
                .sorted { $0.plays != $1.plays ? $0.plays > $1.plays : lastPlayed[$0.id]! > lastPlayed[$1.id]! }
        }
        mostPlayed = Array(ranked(plays).prefix(10))
        mostPlayedThisMonth = Array(ranked(month).prefix(10))

        let played = Set(plays.map(\.releaseId))
        neverPlayed = owned.filter { !played.contains($0.releaseId) && Self.playable($0) }
            .sorted { ($0.added ?? "~") < ($1.added ?? "~") }

        stylusMinutes = plays.filter { stylusCleaned == nil || $0.started >= stylusCleaned! }
            .filter { byId[$0.releaseId].map { CrateStats.format(of: $0.formats) == "Vinyl" } ?? true }
            .map(\.seconds).reduce(0, +) / 60

        let today = calendar.startOfDay(for: now)
        lastThirtyDays = (0..<30).reversed().map { back in
            let day = calendar.date(byAdding: .day, value: -back, to: today)!
            return plays.filter { calendar.isDate($0.started, inSameDayAs: day) }.map(\.seconds).reduce(0, +) / 60
        }
    }

    /// Records, CDs and tapes: things you put on. DVDs and box-set extras aren't.
    public static func playable(_ item: DiscogsItem) -> Bool {
        ["Vinyl", "CD", "Cassette"].contains(CrateStats.format(of: item.formats))
    }
}

// MARK: - Pick me a record

public enum PickLean: String, Sendable, Codable, CaseIterable, Identifiable {
    case mix, favourites, waiting, unfamiliar
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .mix: "A mix"
        case .favourites: "Favourites"
        case .waiting: "Been waiting"
        case .unfamiliar: "New to you"
        }
    }
}

public struct Pick: Sendable, Equatable {
    public let item: DiscogsItem
    /// One line on why, addressed to her.
    public let reason: String
}

/// Chooses one record from her shelf for right now. Works offline, from the collection and the log.
public enum PlayPicker {
    struct Scored { let item: DiscogsItem; let score: Double; let reason: String }
    public static func pick<R: RandomNumberGenerator>(
        from items: [DiscogsItem], plays: [Play], after last: DiscogsItem? = nil, lean: PickLean = .mix,
        exclude: Set<Int> = [], logStarted: Date? = nil, now: Date = .now, calendar: Calendar = .current,
        using rng: inout R
    ) -> Pick? {
        // Before the log began Crate knows nothing about what she played, so an unlogged record
        // is only "not played" if she got it after Crate started counting.
        let since = logStarted ?? plays.map(\.started).min() ?? now
        var seen = Set<Int>()
        let owned = items.filter { $0.kind == .collection && ListeningStats.playable($0) && seen.insert($0.releaseId).inserted }
        let playsById = Dictionary(grouping: plays, by: \.releaseId)
        let lastArtist = last.map { DisplayName.clean($0.artist).lowercased() }
        let artistCounts = Dictionary(grouping: owned) { DisplayName.clean($0.artist).lowercased() }.mapValues(\.count)
        let bucket = timeOfDay(now, calendar)
        let iso = ISO8601DateFormatter()

        // Records she has put on soon after the last one.
        var followOns: [Int: Int] = [:]
        if let last {
            let after = plays.filter { $0.releaseId == last.releaseId }
            for p in after {
                for q in plays where q.releaseId != last.releaseId
                    && q.started > p.started && q.started.timeIntervalSince(p.ended) < 3 * 3600 {
                    followOns[q.releaseId, default: 0] += 1
                }
            }
        }

        let weights: (fav: Double, wait: Double, new: Double) = switch lean {
        case .mix: (1, 1, 1)
        case .favourites: (2.5, 0.3, 0.2)
        case .waiting: (0.3, 2.5, 0.6)
        case .unfamiliar: (0.2, 0.6, 2.5)
        }

        let scored: [Scored] = owned.compactMap { item in
            let id = item.releaseId
            if exclude.contains(id) || id == last?.releaseId { return nil }
            let mine = playsById[id] ?? []
            if mine.contains(where: { calendar.isDate($0.started, inSameDayAs: now) }) { return nil }
            let artist = DisplayName.clean(item.artist).lowercased()
            if let lastArtist, artist == lastArtist { return nil }

            var parts: [(Double, String)] = []
            if let last {
                if let n = followOns[id] { parts.append((min(Double(n), 3) * 3, "You've played it after \(last.title) before")) }
                let style = (item.styles.isEmpty ? item.genres : item.styles).first { (last.styles.isEmpty ? last.genres : last.styles).contains($0) }
                if let style { parts.append((2, "\(style), like \(last.title)")) }
                if let label = item.labels.first, label == last.labels.first, !label.lowercased().contains("not on label") {
                    parts.append((1.5, "Same label as \(last.title): \(DisplayName.clean(label))"))
                }
                if let y = item.year, let ly = last.year, y / 10 == ly / 10 { parts.append((1, "Also from the \(y / 10 * 10)s")) }
            }
            let atThisHour = mine.filter { timeOfDay($0.started, calendar) == bucket }.count
            if atThisHour > 0 { parts.append((min(Double(atThisHour), 2) * 1.5, "You tend to play it in the \(bucket)")) }

            // Favourites: what she plays most, and artists she collects deeply.
            if !mine.isEmpty { parts.append((min(Double(mine.count), 6) * 0.8 * weights.fav, "One of your most played")) }
            if (artistCounts[artist] ?? 0) >= 4 && artist != "various" {
                parts.append((1 * weights.fav, "You have \(artistCounts[artist]!) by \(DisplayName.clean(item.artist))"))
            }
            // Waiting: the longer since it was last on (or since she got it), the stronger.
            let addedOn = item.added.flatMap { iso.date(from: $0) }
            let gotItSinceLog = addedOn.map { $0 >= since } ?? false
            let lastOn = mine.map(\.ended).max() ?? addedOn
            if let lastOn {
                let days = now.timeIntervalSince(lastOn) / 86_400
                if days > 30 {
                    let reason = !mine.isEmpty ? "Not played since \(monthName(lastOn, now, calendar))"
                        : gotItSinceLog ? "Not played since you got it in \(monthName(lastOn, now, calendar))"
                        : "In your crate since \(year(lastOn, calendar))"
                    parts.append((min(days / 60, 3) * weights.wait, reason))
                }
            }
            // New to you: never played, and an artist she has little of.
            if mine.isEmpty {
                parts.append((2 * weights.new, gotItSinceLog ? "You haven't played it since you got it" : "Not in your listening log yet"))
                if (artistCounts[artist] ?? 0) == 1 { parts.append((1 * weights.new, "The only \(DisplayName.clean(item.artist)) record you have")) }
            }
            let score = parts.map(\.0).reduce(0, +)
            let reason = parts.max { $0.0 < $1.0 }?.1 ?? "From your shelf"
            return Scored(item: item, score: score, reason: reason)
        }
        guard !scored.isEmpty else { return nil }

        // The best dozen, then chance decides, weighted by how well each fits.
        let top = scored.sorted { $0.score > $1.score }.prefix(12)
        let total = top.map { $0.score + 0.5 }.reduce(0, +)
        var roll = Double.random(in: 0..<total, using: &rng)
        for s in top {
            roll -= s.score + 0.5
            if roll < 0 { return Pick(item: s.item, reason: s.reason) }
        }
        return top.last.map { Pick(item: $0.item, reason: $0.reason) }
    }

    public static func pick(from items: [DiscogsItem], plays: [Play], after last: DiscogsItem? = nil,
                            lean: PickLean = .mix, exclude: Set<Int> = [], logStarted: Date? = nil) -> Pick? {
        var rng = SystemRandomNumberGenerator()
        return pick(from: items, plays: plays, after: last, lean: lean, exclude: exclude, logStarted: logStarted, using: &rng)
    }

    static func timeOfDay(_ d: Date, _ calendar: Calendar) -> String {
        switch calendar.component(.hour, from: d) {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<22: "evening"
        default: "late night"
        }
    }
    static func year(_ d: Date, _ c: Calendar) -> String { String(c.component(.year, from: d)) }
    static func monthName(_ d: Date, _ now: Date, _ c: Calendar) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_AU")
        f.dateFormat = c.isDate(d, equalTo: now, toGranularity: .year) ? "MMMM" : "MMMM yyyy"
        return f.string(from: d)
    }
}

// MARK: - What the microphone heard

/// Turns a song the microphone recognised (artist and song title) into a record on her shelf.
public enum HeardMatch {
    /// Owned releases by that artist: the records it might be.
    public static func candidates(artist: String, in items: [DiscogsItem]) -> [DiscogsItem] {
        let heard = normal(artist)
        guard !heard.isEmpty else { return [] }
        var seen = Set<Int>()
        return items.filter { item in
            guard item.kind == .collection, ListeningStats.playable(item), seen.insert(item.releaseId).inserted else { return false }
            // "Beyoncé & JAY-Z" heard, "Beyoncé" owned; or each of a record's artists.
            return item.artist.components(separatedBy: ", ").contains { owned in
                let o = normal(DisplayName.clean(owned))
                return !o.isEmpty && o != "various" && (o == heard || containsWords(heard, o) || containsWords(o, heard))
            }
        }
    }

    /// The release and track a song title is on, given the candidates' tracklists.
    public static func locate(song: String, in tracklists: [Int: [Track]]) -> (releaseId: Int, track: Track)? {
        let s = normalTitle(song)
        guard !s.isEmpty else { return nil }
        // Exact titles first, then one inside the other ("Thinkin Bout You" / "Thinkin Bout You (Live)").
        for exact in [true, false] {
            for (id, tracks) in tracklists.sorted(by: { $0.key < $1.key }) {
                if let t = tracks.first(where: { tr in
                    let n = normalTitle(tr.title)
                    return exact ? n == s : (n.count >= 4 && s.count >= 4 && (containsWords(n, s) || containsWords(s, n)))
                }) { return (id, t) }
            }
        }
        return nil
    }

    static func normal(_ s: String) -> String {
        let lowered = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .replacingOccurrences(of: "&", with: " and ")
        let words = lowered.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return (words.first == "the" ? words.dropFirst() : words[...]).joined(separator: " ")
    }

    /// A song title without "(Remastered 2011)", "- Live", "[Bonus Track]".
    static func normalTitle(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        if let dash = t.range(of: " - ") { t = String(t[..<dash.lowerBound]) }
        return normal(t)
    }

    static func containsWords(_ haystack: String, _ needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        return " \(haystack) ".contains(" \(needle) ")
    }
}
