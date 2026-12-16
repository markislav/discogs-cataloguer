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
/// With no signal (`discogs` nil) only step 2 runs.
public enum ItemCheck {
    public static func run(barcodes: [String], coverText: String,
                           index: LibraryIndex, discogs: DiscogsSearching?) async -> ItemVerdict? {
        let codes = barcodes.map(Norm.digits).filter { $0.count >= 8 }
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

        let lines = CoverText.lines(coverText, limit: 3)
        guard !lines.isEmpty else { return nil }
        if let owned = index.match(text: lines.joined(separator: " "), limit: 1).first {
            return ItemVerdict(title: "\(owned.artist) - \(owned.title)", releaseId: owned.releaseId, alternatives: [],
                               ownership: index.ownership(releaseId: owned.releaseId, masterId: owned.masterId),
                               source: .library)
        }

        guard let discogs else { return nil }
        let id = Identifier(discogs: discogs, reader: nil)
        guard case .candidates(let ranked, _, _)? = try? await id.start(onDevice: Evidence(ocrText: coverText), photos: []) else {
            return nil
        }
        let named = ranked.filter { $0.reasons.contains("Artist and title on the cover") }
        guard let top = named.first else { return nil }
        return ItemVerdict(title: top.title, releaseId: top.id, alternatives: named,
                           ownership: index.ownership(of: named), source: .cover)
    }
}
