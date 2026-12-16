import Foundation

/// The answer for a photo of one item (a single CD, record or tape rather than a shelf).
public struct ItemVerdict: Sendable, Equatable {
    public enum Source: String, Sendable { case barcode, library, cover }

    /// Display name, e.g. "Jimmy Barnes - Soul Deep".
    public let title: String
    /// Best Discogs release, when one was looked up (nil when it matched the library offline).
    public let releaseId: Int?
    /// Other releases that fit (e.g. pressings sharing a barcode).
    public let alternatives: [Candidate]
    public let ownership: Ownership
    public let source: Source
}

/// Works out whether a photo shows one item, and whether it's already owned:
/// 1. a barcode → Discogs (exact pressing),
/// 2. the cover's big text → her library on the phone (works with no signal),
/// 3. the cover's big text → Discogs, kept only when the cover names both artist and title.
/// 4. when those fail and `reader` is given (an on-device model), its artist and title → library, then Discogs.
/// With no signal (`discogs` nil) only the library steps run.
public enum ItemCheck {
    /// Turns a cover's text into artist and title (nil when unsure).
    public typealias CoverReader = @Sendable (String) async -> ItemFacts?

    public static func run(barcodes: [String], coverText: String,
                           index: LibraryIndex, discogs: DiscogsSearching?,
                           reader: CoverReader? = nil, seen: SeenItem? = nil) async -> ItemVerdict? {
        let codes = (barcodes + [seen?.barcode ?? ""]).map(Norm.digits).filter { $0.count >= 8 }
        if let discogs, !codes.isEmpty {
            let id = Identifier(discogs: discogs, reader: nil)
            if case .candidates(let ranked, _, _)? = try? await id.start(onDevice: Evidence(barcodes: codes), photos: []) {
                let matching = ranked.filter { $0.reasons.contains("Barcode matches") }
                let pool = matching.isEmpty ? ranked : matching
                if let top = pool.first {
                    return ItemVerdict(title: top.title, releaseId: top.id, alternatives: pool,
                                       ownership: index.ownership(of: pool), source: .barcode)
                }
            }
        }

        // Gemini read the cover: trust what it says is printed, before guessing from the phone's text.
        if let seen, let verdict = await fromSeen(seen, index: index, discogs: discogs) { return verdict }

        let lines = CoverText.lines(coverText, limit: 3)
        guard !lines.isEmpty else { return nil }
        if let owned = index.match(text: lines.joined(separator: " "), limit: 1).first {
            return ItemVerdict(title: "\(owned.artist) - \(owned.title)", releaseId: owned.releaseId, alternatives: [],
                               ownership: index.ownership(releaseId: owned.releaseId, masterId: owned.masterId),
                               source: .library)
        }

        if let discogs {
            let id = Identifier(discogs: discogs, reader: nil)
            if case .candidates(let ranked, _, _)? = try? await id.start(onDevice: Evidence(ocrText: coverText), photos: []) {
                let named = ranked.filter { $0.reasons.contains("Artist and title on the cover") }
                if let top = named.first {
                    return ItemVerdict(title: top.title, releaseId: top.id, alternatives: named,
                                       ownership: index.ownership(of: named), source: .cover)
                }
            }
        }

        // Last try: let the reader tidy the cover text into artist and title.
        guard let reader, let facts = await reader(coverText),
              !facts.artist.isEmpty || !facts.title.isEmpty else { return nil }
        let tidy = [facts.artist, facts.title].filter { !$0.isEmpty }.joined(separator: " ")
        if let owned = index.match(text: tidy, limit: 1).first {
            return ItemVerdict(title: "\(owned.artist) - \(owned.title)", releaseId: owned.releaseId, alternatives: [],
                               ownership: index.ownership(releaseId: owned.releaseId, masterId: owned.masterId),
                               source: .library)
        }
        guard let discogs, !facts.artist.isEmpty, !facts.title.isEmpty else { return nil }
        var evidence = Evidence(ocrText: coverText)
        evidence.merge(facts)
        let id = Identifier(discogs: discogs, reader: nil)
        guard case .candidates(let ranked, _, _)? = try? await id.start(onDevice: evidence, photos: []) else { return nil }
        // The reader can guess wrong: keep only releases whose artist and title really are on the cover.
        let named = ranked.filter { CoverText.overlap($0, ocr: coverText) >= 0.75 }
        guard let top = named.first else { return nil }
        return ItemVerdict(title: top.title, releaseId: top.id, alternatives: named,
                           ownership: index.ownership(of: named), source: .cover)
    }

    static func fromSeen(_ seen: SeenItem, index: LibraryIndex, discogs: DiscogsSearching?) async -> ItemVerdict? {
        if let owned = index.checkSeen([seen], ocr: []).first?.matches.first {
            return ItemVerdict(title: "\(owned.artist) - \(owned.title)", releaseId: owned.releaseId, alternatives: [],
                               ownership: index.ownership(releaseId: owned.releaseId, masterId: owned.masterId),
                               source: .library)
        }
        guard let discogs else { return nil }
        for params in Recommender.lookupQueries(seen: seen) {
            var query = params
            query["per_page"] = "10"
            guard let hits = try? await discogs.searchCandidates(query) else { return nil }
            let fits = hits.filter { Recommender.plausible($0, seen: seen) }
            if let top = fits.first {
                return ItemVerdict(title: top.title, releaseId: top.id, alternatives: fits,
                                   ownership: index.ownership(of: fits), source: .cover)
            }
        }
        return nil
    }
}
