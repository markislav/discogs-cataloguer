import Foundation

public enum MediaFormat: String, CaseIterable, Identifiable, Sendable {
    case auto = "Any", vinyl = "Vinyl", cd = "CD", cassette = "Cassette", dvd = "DVD"
    public var id: String { rawValue }
    /// Discogs format name, or nil for "any".
    public var discogsName: String? { self == .auto ? nil : rawValue }
}

/// Everything known about the physical item, from on-device reading, an optional
/// Claude photo read, the owner's answers and manual entry.
public struct Evidence: Sendable, Equatable {
    public var format: MediaFormat = .auto
    public var barcodes: [String] = []        // digits only
    public var ocrText: String = ""           // all text the phone recognised, joined
    public var artist: String?
    public var title: String?
    public var label: String?
    public var catnos: [String] = []
    public var matrix: [String] = []          // runout / matrix etchings
    public var country: String?               // Discogs country name, e.g. "UK"
    public var year: String?
    /// Owner's answers to "which X is on your copy?" questions.
    public var constraints: [Constraint] = []
    /// Attributes the owner couldn't answer, so we don't ask again.
    public var skipped: Set<Attribute> = []
    public var runoutSkipped = false

    public init(format: MediaFormat = .auto, barcodes: [String] = [], ocrText: String = "") {
        self.format = format
        self.barcodes = barcodes.map(Norm.digits).filter { $0.count >= 6 }
        self.ocrText = ocrText
    }

    /// Merge in facts read from photos (by an AI reader or typed by the owner). Existing values win,
    /// unless `overriding` (a later, better reader correcting an earlier one).
    public mutating func merge(_ f: ItemFacts, overriding: Bool = false) {
        if overriding {
            artist = f.artist.nonEmpty ?? artist
            title = f.title.nonEmpty ?? title
            label = f.label.nonEmpty ?? label
            country = f.country.nonEmpty ?? country
            year = f.year.nonEmpty ?? year
        }
        artist = artist ?? f.artist.nonEmpty
        title = title ?? f.title.nonEmpty
        label = label ?? f.label.nonEmpty
        country = country ?? f.country.nonEmpty
        year = year ?? f.year.nonEmpty
        catnos = Array(Set(catnos + f.catalogNumbers.filter { !$0.isEmpty }))
        barcodes = Array(Set(barcodes + f.barcodes.map(Norm.digits).filter { $0.count >= 6 }))
        matrix = Array(Set(matrix + f.matrix.filter { !$0.isEmpty }))
        if format == .auto, let fmt = MediaFormat(rawValue: f.format) { format = fmt }
    }
}

public enum Attribute: String, Sendable, Hashable, CaseIterable {
    case country, catno, label, year
}

public struct Constraint: Sendable, Equatable {
    public let attribute: Attribute
    public let value: String
    public init(_ attribute: Attribute, _ value: String) { self.attribute = attribute; self.value = value }
}

/// Facts extracted from photos (Claude's structured output, or manual entry).
public struct ItemFacts: Sendable, Equatable {
    public var artist = "", title = "", label = "", country = "", year = "", format = ""
    public var catalogNumbers: [String] = []
    public var barcodes: [String] = []
    public var matrix: [String] = []
    public init(artist: String = "", title: String = "", label: String = "", catalogNumbers: [String] = [],
                barcodes: [String] = [], matrix: [String] = [], country: String = "", year: String = "", format: String = "") {
        self.artist = artist; self.title = title; self.label = label; self.catalogNumbers = catalogNumbers
        self.barcodes = barcodes; self.matrix = matrix; self.country = country; self.year = year; self.format = format
    }
}

/// One Discogs release that might be the item.
public struct Candidate: Identifiable, Sendable, Equatable, Codable {
    public let id: Int
    public var masterId: Int?
    public let title: String               // "Artist - Title"
    public let country: String
    public let year: String
    public let formats: [String]           // ["Vinyl", "LP", "Album", "Reissue"]
    public let labels: [String]
    public let catnos: [String]
    /// Barcode and other identifier values (Discogs search includes matrix/runout text here).
    public var identifiers: [String]
    public let thumbURL: URL?
    public var genres: [String] = []
    public var styles: [String] = []
    /// Discogs community counts: how many users own / want this release.
    public var have: Int?
    public var want: Int?
    public var score: Double = 0
    public var reasons: [String] = []

    /// "Vinyl, LP, Album, Reissue, Single Sided": each word once (multi-disc sets repeat them).
    public var formatLine: String {
        var seen = Set<String>()
        return formats.filter { seen.insert($0.lowercased()).inserted }.joined(separator: ", ")
    }
    public var webURL: URL { URL(string: "https://www.discogs.com/release/\(id)")! }

    /// What sets each option apart from the others, for a list of pressings that otherwise look
    /// the same (K-pop versions share a title and catalogue number: "Jaehyun Ver.", "Photobook").
    /// Keyed by id; empty text when nothing on Discogs tells it apart.
    /// `basics: false` leaves out country, year, label and number, which each row already shows.
    public static func differences(_ options: [Candidate], basics: Bool = true) -> [Int: String] {
        func parts(_ c: Candidate) -> [String] {
            var seen = Set<String>()
            let title = c.title.components(separatedBy: " - ").dropFirst().joined(separator: " - ")
            let shown = basics ? [c.country, c.year] + c.labels.prefix(1) + c.catnos.prefix(1) : []
            return ([title] + shown + c.formats)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        }
        let all = options.map(parts)
        let common = all.dropFirst().reduce(Set(all.first?.map { $0.lowercased() } ?? [])) { $0.intersection($1.map { $0.lowercased() }) }
        var out: [Int: String] = [:]
        for (c, p) in zip(options, all) {
            out[c.id] = options.count < 2 ? "" : p.filter { !common.contains($0.lowercased()) }.joined(separator: " · ")
        }
        return out
    }

    public init(id: Int, title: String, country: String, year: String, formats: [String], labels: [String],
                catnos: [String], identifiers: [String], thumbURL: URL? = nil) {
        self.id = id; self.title = title; self.country = country; self.year = year; self.formats = formats
        self.labels = labels; self.catnos = catnos; self.identifiers = identifiers; self.thumbURL = thumbURL
    }

    func withMaster(_ id: Int?) -> Candidate { var c = self; c.masterId = id; return c }
    func withDetails(genres: [String], styles: [String], have: Int?, want: Int?) -> Candidate {
        var c = self; c.genres = genres; c.styles = styles; c.have = have; c.want = want; return c
    }

    func value(of a: Attribute) -> String {
        switch a {
        case .country: return country
        case .catno: return catnos.first ?? ""
        case .label: return labels.first ?? ""
        case .year: return year
        }
    }
}

public struct Question: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case choose(Attribute, options: [String])
        case runout
    }
    public let kind: Kind
    public let text: String
    public let reason: String
}

enum Norm {
    /// Uppercase letters and digits only: "SHVL-804 a" -> "SHVL804A".
    static func key(_ s: String) -> String {
        String(s.uppercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII })
    }
    static func digits(_ s: String) -> String { String(s.filter(\.isNumber)) }
    /// Barcode digits without padding zeros: UPC-A, EAN-13 and GTIN-14 spellings of the same code
    /// ("0 81227 97977 2", "0081227979772") compare equal.
    static func gtin(_ s: String) -> String {
        let d = digits(s).drop { $0 == "0" }
        return String(d)
    }
}

extension String {
    var nonEmpty: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
