import Foundation

/// Makes searches out of the text the phone read on a cover, for when there's no barcode
/// or catalogue number. Lines are expected biggest-text-first (titles are usually largest).
public enum CoverText {
    /// Printed boilerplate that never names the release.
    static let noise: Set<String> = ["stereo", "mono", "compact", "disc", "digital", "audio", "cd", "lp",
                                     "dolby", "nr", "hx", "pro", "remastered", "parental", "advisory",
                                     "explicit", "content", "made", "in", "printed", "manufactured",
                                     "includes", "featuring", "the", "hit", "single", "new", "album"]

    /// Cleaned cover lines worth searching on, biggest first.
    public static func lines(_ ocr: String, limit: Int = 5) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for raw in ocr.split(separator: "\n") {
            let words = Text.tokens(String(raw), dropStopwords: false)
            let meaningful = words.filter { w in w.count >= 2 && w.contains(where: \.isLetter) && !noise.contains(w) }
            guard !meaningful.isEmpty, meaningful.joined().count >= 3 else { continue }
            // Mostly digits or punctuation: a catalogue number, price or track time, not a name.
            let letters = raw.filter(\.isLetter).count
            guard Double(letters) / Double(max(1, raw.filter { !$0.isWhitespace }.count)) >= 0.6 else { continue }
            let line = words.filter { $0.contains(where: \.isLetter) }.joined(separator: " ")
            guard seen.insert(line).inserted else { continue }
            out.append(line)
            if out.count == limit { break }
        }
        return out
    }

    /// Free-text Discogs queries, most specific first.
    public static func queries(_ ocr: String) -> [String] {
        let l = lines(ocr, limit: 4)
        var qs: [String] = []
        func add(_ parts: [String]) {
            let q = parts.joined(separator: " ")
            if q.count >= 4, !qs.contains(q) { qs.append(q) }
        }
        if l.count >= 3 { add(Array(l.prefix(3))) }
        if l.count >= 2 { add([l[0], l[1]]) }
        if l.count >= 3 { add([l[0], l[2]]); add([l[1], l[2]]) }
        for line in l where line.split(separator: " ").count >= 2 { add([line]) }
        if qs.isEmpty, let first = l.first { add([first]) }
        return Array(qs.prefix(6))
    }

    /// Catalogue-number-looking strings (e.g. "TVD93344", "CDP 7 46208 2" is left to the barcode).
    public static func catnoGuesses(_ ocr: String) -> [String] {
        let pattern = #"\b[A-Z]{2,6}[ -]?\d{3,7}[A-Z]?\b"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = ocr as NSString
        var out: [String] = []
        for m in re.matches(in: ocr, range: NSRange(location: 0, length: ns.length)) {
            let s = ns.substring(with: m.range)
            if !out.contains(s) { out.append(s) }
        }
        return Array(out.prefix(3))
    }

    /// Best guesses for the "type what's printed" form: biggest line as artist, next as title.
    public static func formGuess(_ ocr: String) -> (artist: String, title: String, catno: String) {
        let raw = ocr.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }
        let keep = Set(lines(ocr, limit: 2))
        let picked = raw.filter { keep.contains(Text.tokens($0, dropStopwords: false).filter { $0.contains(where: \.isLetter) }.joined(separator: " ")) }
        var unique: [String] = []
        for p in picked where !unique.contains(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) { unique.append(p) }
        return (unique.first ?? "", unique.dropFirst().first ?? "", catnoGuesses(ocr).first ?? "")
    }

    /// How much of a candidate's artist and title appears in the cover text (0…1).
    public static func overlap(_ c: Candidate, ocr: String) -> Double {
        let hay = Text.tokens(ocr, dropStopwords: false)
        let needles = Text.tokens(c.title.replacingOccurrences(of: #"\s*\(\d+\)"#, with: "", options: .regularExpression),
                                  dropStopwords: true)
        return Text.coverage(needles, in: hay)
    }
}
