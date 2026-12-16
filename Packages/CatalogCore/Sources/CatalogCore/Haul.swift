import Foundation

/// A box in normalised photo coordinates (0…1, origin bottom-left as Vision gives them).
public struct Box: Sendable, Equatable, Codable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var area: Double { width * height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public func contains(x px: Double, y py: Double) -> Bool { px >= x && px <= x + width && py >= y && py <= y + height }
    public func intersection(_ o: Box) -> Double {
        let w = min(x + width, o.x + o.width) - max(x, o.x)
        let h = min(y + height, o.y + o.height) - max(y, o.y)
        return w > 0 && h > 0 ? w * h : 0
    }
    /// Grown by `factor` around its centre, kept inside the photo.
    public func grown(_ factor: Double) -> Box {
        let w = min(1, width * factor), h = min(1, height * factor)
        return Box(x: min(max(0, midX - w / 2), 1 - w), y: min(max(0, midY - h / 2), 1 - h), width: w, height: h)
    }
}

/// One item found in a haul photo.
public struct HaulRegion: Sendable, Equatable {
    public var box: Box
    public var barcodes: [String]
    /// Text read inside the item, biggest first.
    public var text: String
    public init(box: Box, barcodes: [String], text: String) { self.box = box; self.barcodes = barcodes; self.text = text }
}

/// Splits a flat-lay photo into items: each detected rectangle is an item, every barcode
/// belongs to one item, and text goes to the item it sits on.
public enum HaulLayout {
    public struct Code: Sendable { public let value: String; public let box: Box
        public init(value: String, box: Box) { self.value = value; self.box = box } }

    public static func regions(rects: [Box], codes: [Code], lines: [TextLine]) -> [HaulRegion] {
        // Biggest first; drop boxes mostly inside one already kept (a booklet inside its case,
        // or a sticker on a sleeve).
        var kept: [Box] = []
        for r in rects.sorted(by: { $0.area > $1.area }) where r.area >= 0.004 {
            if !kept.contains(where: { $0.intersection(r) >= 0.6 * r.area }) { kept.append(r) }
        }
        var regions = kept.map { HaulRegion(box: $0, barcodes: [], text: "") }

        // Barcodes: to the smallest item containing them. Two different barcodes in one box
        // means the box spans two items, so the extra one becomes its own item.
        var seen = Set<String>()
        for code in codes where seen.insert(code.value).inserted {
            let holders = regions.indices.filter { regions[$0].box.contains(x: code.box.midX, y: code.box.midY) }
                .sorted { regions[$0].box.area < regions[$1].box.area }
            if let i = holders.first(where: { regions[$0].barcodes.isEmpty }) {
                regions[i].barcodes.append(code.value)
            } else {
                regions.append(HaulRegion(box: code.box.grown(3), barcodes: [code.value], text: ""))
            }
        }

        // Text: to the smallest item it sits on, biggest lettering first.
        var texts = Array(repeating: [TextLine](), count: regions.count)
        for line in lines {
            let holders = regions.indices.filter { regions[$0].box.contains(x: line.midX, y: line.midY) }
            if let i = holders.min(by: { regions[$0].box.area < regions[$1].box.area }) { texts[i].append(line) }
        }
        for i in regions.indices {
            regions[i].text = texts[i].sorted { $0.height > $1.height }.map(\.text).joined(separator: "\n")
        }

        // Items with nothing to go on are just shapes on the table.
        regions.removeAll { $0.barcodes.isEmpty && $0.text.filter(\.isLetter).count < 3 }
        // Reading order: top to bottom, then left to right.
        return regions.sorted { abs($0.box.midY - $1.box.midY) > 0.08 ? $0.box.midY > $1.box.midY : $0.box.midX < $1.box.midX }
    }
}

/// What the app worked out for one item of a haul.
public enum HaulStatus: Sendable, Equatable {
    /// One release, ready to add.
    case identified(Candidate)
    /// Several pressings fit; the owner picks (best guess first).
    case choose([Candidate])
    case notFound
}

public enum HaulIdentifier {
    /// Free identification of one item: barcode, then cover text.
    /// `seen`: what Gemini read on this item, when the whole haul photo went to Gemini.
    public static func identify(_ region: HaulRegion, discogs: DiscogsSearching, readers: [PhotoReading] = [],
                                photo: PhotoInput? = nil, seen: SeenItem? = nil) async throws -> (HaulStatus, cost: Double) {
        let id = Identifier(discogs: discogs, readers: readers)
        var evidence = Evidence(barcodes: region.barcodes, ocrText: region.text)
        if let seen { evidence.merge(seen.facts) }
        let step = try await id.start(onDevice: evidence, photos: photo.map { [$0] } ?? [])
        let cost = await id.aiCost
        guard case let .candidates(allRanked, confident, _) = step else { return (.notFound, cost) }
        // When Gemini read the item, results that don't fit what's printed on it are out
        // (a search for "Sammi" turning up Samm Henshaw).
        let ranked = seen.map { s in allRanked.filter { Recommender.plausible($0, seen: s) || !$0.reasons.filter { $0.hasPrefix("Barcode") }.isEmpty } } ?? allRanked
        guard let top = ranked.first else { return (.notFound, cost) }
        if (confident && top.id == allRanked.first?.id) || ranked.count == 1 && seen == nil { return (.identified(top), cost) }
        if seen != nil, ranked.count == 1 { return (.choose(ranked), cost) }
        // Text-only matches must name artist and title, or it's a guess the owner should see.
        let backed = ranked.filter { !$0.reasons.isEmpty }
        return (backed.isEmpty ? .notFound : .choose(Array(backed.prefix(10))), cost)
    }
}
