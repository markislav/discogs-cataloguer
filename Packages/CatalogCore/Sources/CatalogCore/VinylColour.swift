import Foundation

/// Coloured vinyl: what colour a release is (from Discogs' format text, "Translucent 'Beer Bottle'"),
/// what colour a sticker says the record in the photo is ("Limited edition coke bottle clear vinyl"),
/// and whether the two agree.
public enum VinylColour {
    /// What a sticker or cover says about the vinyl's colour.
    public enum Seen: Sendable, Equatable {
        /// Nothing said.
        case none
        /// "Coloured vinyl", with no colour named.
        case anyColour
        /// The words that name it ("beer", "bottle", "translucent"; "caudal", "blue").
        case named(Set<String>)
    }

    static let hues: Set<String> = [
        "red", "blue", "green", "yellow", "orange", "purple", "violet", "pink", "white", "black", "gold", "silver",
        "grey", "brown", "cream", "bone", "beige", "teal", "turquoise", "aqua", "magenta", "maroon", "burgundy",
        "cyan", "lilac", "lavender", "mint", "olive", "navy", "tan", "peach", "coral", "ruby", "sapphire", "emerald",
        "amber", "jade", "indigo", "cobalt", "crimson", "scarlet", "rose", "sky", "ocean", "sea", "sand", "cherry",
        "lemon", "lime", "tangerine", "coke", "beer", "bottle", "milky", "ivory", "oxblood", "blood", "bubblegum",
        "caramel", "honey", "mustard", "rust", "copper", "bronze", "opal", "pearl", "seafoam", "forest", "glass",
        "clear", "translucent", "smoke", "smoky", "crystal", "glitter", "metallic", "neon",
    ]
    static let patterns: Set<String> = [
        "splatter", "marble", "swirl", "galaxy", "haze", "sunburst", "starburst", "picture", "zoetrope", "glow",
        "opaque", "split", "colour", "coloured", "variant", "tie", "dye",
    ]
    /// Words that come with colour text but don't tell one colour from another.
    static let filler: Set<String> = [
        "vinyl", "lp", "lps", "colour", "coloured", "variant", "limited", "edition", "ltd", "exclusive", "the", "a",
        "an", "and", "with", "in", "on", "of", "disc", "discs", "record", "records", "pressing", "gram", "g",
        "heavyweight", "x", "only", "copies", "numbered", "indie", "store", "shop", "version", "special", "new",
    ]

    static func words(_ text: String) -> [String] {
        text.lowercased()
            // A "White Label" is a promo pressing with a blank label, not white vinyl (U2 All I Want Is You).
            .replacingOccurrences(of: #"white[ -]?labels?"#, with: "promo", options: .regularExpression)
            .replacingOccurrences(of: "colored", with: "coloured").replacingOccurrences(of: "color", with: "colour")
            .split(whereSeparator: { !$0.isLetter })
            .map { w -> String in
                switch w {
                case "gray": return "grey"
                case "golden": return "gold"
                case "transparent": return "clear"
                case "marbled": return "marble"
                case "splattered": return "splatter"
                case "colours": return "colour"
                default: return String(w)
                }
            }
    }

    /// The colour words in a release's formats (any colour or pattern word, "black" included).
    static func releaseWords(_ formats: [String]) -> Set<String> {
        Set(formats.flatMap(words)).subtracting(filler)
    }

    /// Discogs' colour text for a release: "Beer Bottle Translucent", "Blue Marbled", "Black".
    /// Nil when its formats don't say.
    public static func name(of formats: [String]) -> String? {
        let colourful = formats.filter { f in
            let w = words(f)
            return w.contains { hues.contains($0) || (patterns.contains($0) && $0 != "colour") }
                || (w.contains("coloured") && w.count <= 3)
        }
        guard let first = colourful.first else { return nil }
        return first.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^\[|\]$"#, with: "", options: .regularExpression)
    }

    /// Is the release a coloured pressing (anything but plain black)?
    public static func isColoured(_ formats: [String]) -> Bool {
        let w = Set(formats.flatMap(words))
        if w.contains("coloured") { return true }
        return !w.intersection(hues.union(patterns)).subtracting(["black", "colour", "variant"]).isEmpty
    }

    /// What Gemini read off a sticker or the cover about the vinyl.
    public static func seen(_ text: String?) -> Seen {
        guard let text, !text.isEmpty else { return .none }
        let w = words(text)
        let named = Set(w).subtracting(filler)
        let saysColour = w.contains { hues.contains($0) || patterns.contains($0) }
        guard saysColour else { return .none }
        // "Black vinyl" says nothing worth acting on: most records are black.
        if named.isEmpty || named == ["black"] { return named == ["black"] ? .named(["black"]) : .anyColour }
        return .named(named)
    }

    /// How well a release's colour fits what was read: 1 = every word named is in its colour text.
    public static func fit(_ seen: Seen, _ formats: [String]) -> Double {
        switch seen {
        case .none: return 0
        case .anyColour: return isColoured(formats) ? 0.5 : 0
        case .named(let named):
            if named == ["black"] { return isColoured(formats) ? 0 : 1 }
            guard isColoured(formats) else { return 0 }
            let release = releaseWords(formats)
            return Double(named.filter(release.contains).count) / Double(named.count)
        }
    }

    /// Something more than "black" was named or said.
    public static func isColour(_ seen: Seen) -> Bool {
        switch seen {
        case .none: return false
        case .anyColour: return true
        case .named(let n): return n != ["black"]
        }
    }

    /// "black" for a plain pressing, else Discogs' colour text in lower case ("blue marbled").
    public static func describe(_ formats: [String]) -> String {
        guard isColoured(formats), let n = name(of: formats) else { return "black" }
        return n
    }

    /// The vinyl she owns, said for a reason: "on black", "the blue marbled one".
    static func ownedPhrase(_ items: [DiscogsItem]) -> String {
        let colours = Array(Set(items.map { describe($0.formats) })).sorted()
        if colours == ["black"] { return "on black" }
        return "the " + colours.prefix(2).joined(separator: " and the ") + (colours.count == 1 ? " one" : " ones")
    }

    /// "You have it on black. This one's Beer Bottle Translucent."
    public static func upgradeReason(owned: [DiscogsItem], this colour: String?) -> String {
        let this = colour.map { "This one's \($0)." } ?? "This one's a coloured pressing."
        return "You have it \(ownedPhrase(owned)). \(this)"
    }

    /// A note for a wantlist hit when the colour she wants is known: nil when any pressing will do.
    /// `seen`: what the photo says; `thisColour`: the matched release's colour, when looked up.
    public static func wantNote(seen: Seen, thisColour: String?, wanted: [DiscogsItem]) -> String? {
        let colouredWants = wanted.filter { isColoured($0.formats) }
        guard !colouredWants.isEmpty, colouredWants.count == wanted.count else { return nil }
        let names = Array(Set(colouredWants.map { describe($0.formats) })).sorted()
        let list = names.prefix(2).joined(separator: " or the ")
        if let thisColour, seen == .none || isColour(seen) {
            if colouredWants.contains(where: { fit(.named(releaseWords([thisColour])), $0.formats) >= 0.5 }) {
                return "The \(thisColour) one you want!"
            }
            return "You want the \(list) one. This one's \(thisColour)."
        }
        switch seen {
        case .none:
            return "You want the \(list) one. Check the colour."
        case .anyColour:
            return "You want the \(list) one. This one's coloured: check which."
        case .named:
            if colouredWants.contains(where: { fit(seen, $0.formats) >= 0.5 }) { return "The \(list) one you want!" }
            return "You want the \(list) one. This one isn't."
        }
    }
}
