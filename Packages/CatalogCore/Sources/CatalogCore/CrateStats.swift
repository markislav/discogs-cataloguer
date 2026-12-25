import Foundation

/// Fun numbers about the collection, worked out on the phone from the cached library.
public struct CrateStats: Sendable, Equatable {
    public struct Count: Sendable, Equatable, Identifiable {
        public let name: String
        public let count: Int
        public var id: String { name }
        public init(name: String, count: Int) { self.name = name; self.count = count }
    }

    /// Releases in the collection (copies of the same release counted once).
    public let records: Int
    public let copies: Int
    public let wanted: Int
    public let artists: Int
    /// Vinyl, CD, Cassette, DVD, Other: largest first.
    public let formats: [Count]
    /// "1970s" etc., oldest first.
    public let decades: [Count]
    public let topArtists: [Count]
    public let topLabels: [Count]
    public let topStyles: [Count]
    /// Records added per month for the last 12 months, oldest first ("2026-01").
    public let addedByMonth: [Count]
    public let addedThisYear: Int
    /// Records added in the last 30 days (the first big import makes "this year" meaningless).
    public let addedLast30Days: Int
    public let oldest: DiscogsItem?
    /// Releases she owns more than one copy of, most copies first.
    public let duplicates: [Duplicate]
    /// How many of her records are coloured vinyl (splatter, marble, clear, picture discs).
    public let colouredCount: Int
    /// The first three covers for each top artist, style and label row, worked out with the stats
    /// so the page never filters the whole collection while drawing.
    public let examples: [Filter: [DiscogsItem]]

    public struct Duplicate: Sendable, Equatable, Identifiable {
        public let item: DiscogsItem
        public let copies: Int
        public var id: Int { item.releaseId }
    }

    /// What a tapped stats row stands for.
    public enum Filter: Sendable, Hashable {
        case artist(String), style(String), label(String), decade(Int), format(String)
        /// Added in this month ("2026-05").
        case added(String)
    }

    /// Owned releases (each once) that a stats row counts.
    public static func items(_ items: [DiscogsItem], matching filter: Filter) -> [DiscogsItem] {
        var seen = Set<Int>()
        let unique = items.filter { $0.kind == .collection && seen.insert($0.releaseId).inserted }
        let picked = unique.filter { item in
            switch filter {
            case .artist(let name): return DisplayName.clean(item.artist).lowercased() == name.lowercased()
            case .style(let name): return (item.styles.isEmpty ? item.genres : item.styles).contains(name)
            case .label(let name): return item.labels.first.map(DisplayName.clean) == name
            case .decade(let d): return (item.year ?? 0) / 10 * 10 == d && (item.year ?? 0) > 1800
            case .format(let f): return format(of: item.formats) == f
            case .added(let month): return item.added?.hasPrefix(month) == true
            }
        }
        // Clean each name once, not on every comparison: this sorts hundreds of records.
        return picked.map { (key: DisplayName.clean($0.artist).lowercased(), item: $0) }
            .sorted { $0.key != $1.key ? $0.key < $1.key : ($0.item.year ?? 0) < ($1.item.year ?? 0) }
            .map(\.item)
    }

    public init(_ items: [DiscogsItem], now: Date = .now, calendar: Calendar = .init(identifier: .gregorian)) {
        let owned = items.filter { $0.kind == .collection }
        var seen = Set<Int>()
        let unique = owned.filter { seen.insert($0.releaseId).inserted }

        copies = owned.count
        records = unique.count
        wanted = Set(items.filter { $0.kind == .wantlist }.map(\.releaseId)).count

        let artistNames = unique.map { DisplayName.clean($0.artist) }
        artists = Set(artistNames.map { $0.lowercased() }).subtracting(["various"]).count

        formats = Self.ranked(unique.map { Self.format(of: $0.formats) })

        let decadeCounts = Dictionary(grouping: unique.compactMap(\.year).filter { $0 > 1800 }) { $0 / 10 * 10 }
        decades = decadeCounts.keys.sorted().map { Count(name: "\($0)s", count: decadeCounts[$0]!.count) }

        topArtists = Array(Self.ranked(artistNames.filter { $0.lowercased() != "various" }).prefix(10))
        topLabels = Array(Self.ranked(unique.compactMap { $0.labels.first.map(DisplayName.clean) }
            .filter { $0.lowercased() != "not on label" && !$0.isEmpty }).prefix(10))
        topStyles = Array(Self.ranked(unique.flatMap { $0.styles.isEmpty ? $0.genres : $0.styles }).prefix(10))

        // Added dates are ISO 8601 ("2026-03-14T09:12:00-08:00"); the first 7 characters are the month.
        var utc = calendar
        utc.timeZone = TimeZone(identifier: "UTC")!
        let months: [String] = (0..<12).reversed().compactMap { back in
            guard let d = utc.date(byAdding: .month, value: -back, to: now) else { return nil }
            let c = utc.dateComponents([.year, .month], from: d)
            return String(format: "%04d-%02d", c.year!, c.month!)
        }
        let addedMonths = unique.compactMap { $0.added.map { String($0.prefix(7)) } }
        let perMonth = Dictionary(grouping: addedMonths) { $0 }.mapValues(\.count)
        addedByMonth = months.map { Count(name: $0, count: perMonth[$0] ?? 0) }
        let year = String(format: "%04d", utc.component(.year, from: now))
        addedThisYear = addedMonths.filter { $0.hasPrefix(year) }.count

        let cutoff = now.addingTimeInterval(-30 * 24 * 3600)
        let iso = ISO8601DateFormatter()
        addedLast30Days = unique.filter { item in
            guard let added = item.added, let date = iso.date(from: added) else { return false }
            return date >= cutoff && date <= now.addingTimeInterval(24 * 3600)
        }.count

        let copyCounts = Dictionary(grouping: owned, by: \.releaseId).mapValues(\.count)
        duplicates = unique.compactMap { item in
            let n = copyCounts[item.releaseId] ?? 1
            return n > 1 ? Duplicate(item: item, copies: n) : nil
        }
        .sorted { $0.copies != $1.copies ? $0.copies > $1.copies : $0.item.displayTitle < $1.item.displayTitle }

        oldest = unique.filter { ($0.year ?? 0) > 1800 }.min { $0.year! < $1.year! }
        colouredCount = unique.filter(\.isColouredVinyl).count

        let rows: [Filter] = topArtists.prefix(5).map { .artist($0.name) } + topStyles.prefix(5).map { .style($0.name) }
            + topLabels.prefix(5).map { .label($0.name) }
        examples = Dictionary(uniqueKeysWithValues: rows.map { ($0, Array(Self.items(items, matching: $0).prefix(3))) })
    }

    /// The next round number of records: every 25 below 100, then every 100; e.g. 1,208 → (1,300, 92 to go).
    public var nextMilestone: (target: Int, toGo: Int) {
        let step = records < 100 ? 25 : 100
        let target = (records / step + 1) * step
        return (target, target - records)
    }

    /// The physical format, from Discogs' format names and descriptions.
    public static func format(of formats: [String]) -> String {
        let f = Set(formats.map { $0.lowercased() })
        if f.contains("vinyl") || f.contains("lp") || f.contains("shellac") { return "Vinyl" }
        if f.contains("cd") || f.contains("cdr") || f.contains("sacd") { return "CD" }
        if f.contains("cassette") { return "Cassette" }
        if f.contains("dvd") || f.contains("blu-ray") || f.contains("vhs") || f.contains("dvdr") { return "DVD" }
        return "Other"
    }

    public static func ranked(_ names: [String]) -> [Count] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for n in names where !n.isEmpty {
            if counts[n] == nil { order.append(n) }
            counts[n, default: 0] += 1
        }
        return order.enumerated()
            .sorted { a, b in counts[a.element]! != counts[b.element]! ? counts[a.element]! > counts[b.element]! : a.offset < b.offset }
            .map { Count(name: $0.element, count: counts[$0.element]!) }
    }
}
