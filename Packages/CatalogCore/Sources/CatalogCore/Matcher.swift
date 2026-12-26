import Foundation

/// Deterministic scoring of Discogs candidates against the evidence, and choice of the
/// one question that best splits the remaining candidates. No network, no AI.
public enum Matcher {
    /// Top score needed, and lead over the runner-up, to call a match confident.
    public static let confidentScore: Double = 45
    public static let confidentLead: Double = 20

    public static func rank(_ candidates: [Candidate], evidence e: Evidence) -> [Candidate] {
        let ocr = Norm.key(e.ocrText)
        let catnoKeys = Set(e.catnos.map(Norm.key).filter { $0.count >= 3 })
        let matrixKeys = e.matrix.map(Norm.key).filter { $0.count >= 4 }

        return candidates.map { c in
            var c = c
            var score = 0.0
            var why: [String] = []

            // Barcode: strongest single signal, but shared by some pressings.
            let candDigits = Set(c.identifiers.filter { Norm.digits($0).count >= 8 }.map(Norm.gtin))
            if !e.barcodes.isEmpty, !candDigits.isEmpty {
                if e.barcodes.map(Norm.gtin).contains(where: candDigits.contains) { score += 50; why.append("Barcode matches") }
                else { score -= 30; why.append("Different barcode") }
            }

            // Catalogue number: read/typed, or found in the phone's text recognition.
            let cKeys = c.catnos.map(Norm.key).filter { $0.count >= 3 }
            // A number with no letters only counts on the same label ("5762" is on ZYX, King, Parlophone…).
            let sameLabel = e.label.map { l in c.labels.contains { Norm.key($0).contains(Norm.key(l)) || Norm.key(l).contains(Norm.key($0)) } } ?? false
            let bareOnly = catnoKeys.allSatisfy { !$0.contains(where: \.isLetter) }
            if cKeys.contains(where: catnoKeys.contains) && (!bareOnly || sameLabel) {
                score += 30; why.append("Catalogue number matches")
            } else if cKeys.contains(where: { $0.count >= 4 && ocr.contains($0) }) {
                score += 25; why.append("Catalogue number found in photo text")
            } else if !catnoKeys.isEmpty, !cKeys.isEmpty {
                score -= 10
            }

            // Matrix / runout: decisive between pressings.
            let idKeys = c.identifiers.map(Norm.key).filter { $0.count >= 5 && Norm.digits($0) != $0 }
            var runoutHits = 0
            for k in idKeys {
                if matrixKeys.contains(where: { $0.contains(k) || k.contains($0) }) || (k.count >= 7 && ocr.contains(k)) {
                    runoutHits += 1
                }
            }
            if runoutHits > 0 { score += min(80, Double(runoutHits) * 40); why.append("Runout/matrix matches") }
            else if !matrixKeys.isEmpty, !idKeys.isEmpty { score -= 15 }

            // Label name seen on the item.
            if c.labels.contains(where: { l in
                let k = Norm.key(l); return k.count >= 3 && (ocr.contains(k) || Norm.key(e.label ?? "") == k)
            }) { score += 8; why.append("Label matches") }

            // Country, format, year.
            if let country = e.country {
                if c.country.caseInsensitiveCompare(country) == .orderedSame { score += 15; why.append("Country: \(c.country)") }
                else { score -= 15 }
            }
            if let fmt = e.format.discogsName {
                if c.formats.contains(where: { $0.caseInsensitiveCompare(fmt) == .orderedSame }) { score += 10 }
                else { score -= 40; why.append("Different format") }
            }
            if let y = e.year, !y.isEmpty, c.year == y { score += 5 }
            // Test pressings and promos are rarely what's in her hand, unless the item says so.
            if c.formats.contains(where: { ["test pressing", "promo"].contains($0.lowercased()) }),
               !ocr.contains("test"), !ocr.contains("promo") { score -= 12 }

            // Title/artist sanity (text searches can return unrelated releases).
            if let t = e.title, Norm.key(t).count >= 3, Norm.key(c.title).contains(Norm.key(t)) { score += 5 }
            else if e.title == nil, !e.ocrText.isEmpty {
                let overlap = CoverText.overlap(c, ocr: e.ocrText)
                if overlap >= 0.99 { score += 20; why.append("Artist and title on the cover") }
                else if overlap >= 0.75 { score += 10 }
            }

            // Owner's answers.
            for k in e.constraints {
                if c.value(of: k.attribute).caseInsensitiveCompare(k.value) == .orderedSame { score += 25 }
                else { score -= 25 }
            }

            c.score = score
            c.reasons = why
            return c
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
    }

    public static func isConfident(_ ranked: [Candidate]) -> Bool {
        guard let top = ranked.first, top.score >= confidentScore else { return false }
        guard ranked.count > 1 else { return true }
        return top.score - ranked[1].score >= confidentLead
    }

    /// Candidates still in contention (within `confidentLead` of the leader).
    public static func contenders(_ ranked: [Candidate]) -> [Candidate] {
        guard let top = ranked.first else { return [] }
        return ranked.filter { $0.score > top.score - confidentLead }
    }

    /// The single question that best splits the contenders, or nil if nothing distinguishes them.
    public static func nextQuestion(_ ranked: [Candidate], evidence e: Evidence) -> Question? {
        let group = contenders(ranked)
        guard group.count > 1 else { return nil }
        let asked = Set(e.constraints.map(\.attribute)).union(e.skipped)

        var best: (Attribute, [String])?
        for attr in [Attribute.country, .catno, .label, .year] where !asked.contains(attr) {
            if attr == .country, e.country != nil { continue }
            var counts: [String: Int] = [:]
            for c in group { let v = c.value(of: attr); if !v.isEmpty { counts[v, default: 0] += 1 } }
            guard counts.count >= 2 else { continue }
            let options = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
            if best == nil || options.count > best!.1.count { best = (attr, options) }
        }
        if let (attr, options) = best {
            let shown = Array(options.prefix(8))
            switch attr {
            case .country:
                return Question(kind: .choose(.country, options: shown),
                                text: "Which country is printed on it? Look for “Made in…” or the pressing country on the label or back.",
                                reason: "The remaining pressings differ by country.")
            case .catno:
                return Question(kind: .choose(.catno, options: shown),
                                text: "Which catalogue number is on the spine, back or label?",
                                reason: "The remaining pressings have different catalogue numbers.")
            case .label:
                return Question(kind: .choose(.label, options: shown),
                                text: "Which record label is shown?",
                                reason: "The remaining pressings are on different labels.")
            case .year:
                return Question(kind: .choose(.year, options: shown),
                                text: "Which year is printed (℗ or © on the label or back)?",
                                reason: "The remaining pressings are from different years.")
            }
        }
        // Same country, number, label and year: only the runout can tell them apart.
        let hasRunouts = group.contains { $0.identifiers.contains { Norm.digits($0) != $0 } }
        if hasRunouts, e.matrix.isEmpty, !e.runoutSkipped {
            return Question(kind: .runout,
                            text: "Type what's etched or stamped in the runout (the smooth area around the label on vinyl, or the clear inner ring on a CD).",
                            reason: "These pressings only differ in their runout markings.")
        }
        return nil
    }
}
