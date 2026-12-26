import Foundation

/// The Discogs calls identification needs (stubbed in tests).
public protocol DiscogsSearching: Sendable {
    func searchCandidates(_ params: [String: String]) async throws -> [Candidate]
    func identifierValues(_ releaseId: Int) async throws -> [String]
    /// An album's vinyl pressings (for finding a colour variant).
    func masterVersions(_ masterId: Int, artist: String) async throws -> [Candidate]
}

public extension DiscogsSearching {
    func masterVersions(_ masterId: Int, artist: String) async throws -> [Candidate] { [] }
}

extension DiscogsClient: DiscogsSearching {}

public enum IdentifyStep: Sendable, Equatable {
    /// Ranked candidates. `confident` when the leader clearly wins; otherwise `question`
    /// (if any) is the one thing to ask, and the owner can also just pick from the list.
    case candidates(ranked: [Candidate], confident: Bool, question: Question?)
    /// Nothing found: ask the owner to type artist / title / catalogue number.
    case needDetails
}

/// Cheapest-first identification:
/// 1. barcode + phone-recognised text → Discogs search → local scoring (free)
/// 2. only if that fails: one optional Claude photo read (~$0.001), then the same matching
/// 3. questions are chosen by code from the differences between the remaining pressings.
public actor Identifier {
    private let discogs: DiscogsSearching
    /// Tried in order, cheapest first, until the match is confident.
    private let readers: [PhotoReading]
    public private(set) var evidence = Evidence()
    public private(set) var ranked: [Candidate] = []
    /// Dollars spent on Claude for this item.
    public private(set) var aiCost: Double = 0
    public private(set) var usedAI = false
    /// Names of the readers that were asked ("Apple Intelligence", "Gemini").
    public private(set) var helpedBy: [String] = []
    /// The last reader's error, when every reader failed.
    public private(set) var readerError: String?
    private var progress: (@Sendable (String) -> Void)?
    /// Called with a short status ("Gemini is reading the cover…") as each step starts.
    public func onProgress(_ report: @escaping @Sendable (String) -> Void) { progress = report }
    private var pool: [Int: Candidate] = [:]
    private var detailsFetched: Set<Int> = []

    public init(discogs: DiscogsSearching, reader: PhotoReading?) {
        self.init(discogs: discogs, readers: reader.map { [$0] } ?? [])
    }

    public init(discogs: DiscogsSearching, readers: [PhotoReading]) {
        self.discogs = discogs
        self.readers = readers
    }

    /// `onDevice` holds the barcodes and text the phone recognised. `photos` are only sent to
    /// Claude when the free pass isn't confident and a reader is configured.
    public func start(onDevice: Evidence, photos: [PhotoInput]) async throws -> IdentifyStep {
        evidence = onDevice
        pool = [:]
        // No barcode and a photo reader on hand: it reads the cover next anyway, so skip the slow
        // round of guesses from the phone's own text (one Discogs request each).
        let readerNext = onDevice.barcodes.isEmpty && !photos.isEmpty && !readers.isEmpty
        progress?("Searching Discogs…")
        try await search(coverGuesses: !readerNext)
        if Matcher.isConfident(ranked) && (!evidence.barcodes.isEmpty || readers.isEmpty || photos.isEmpty) { return step() }
        guard !photos.isEmpty else { return step() }
        // With no barcode, the first helper (Gemini when set up) always looks: text alone can be
        // confidently wrong. With a barcode, helpers only look if the barcode wasn't enough.
        let askFirst = evidence.barcodes.isEmpty
        var anyRead = false
        for (i, reader) in readers.enumerated() {
            if Matcher.isConfident(ranked) && !(i == 0 && askFirst) { break }
            let facts: ItemFacts
            progress?("\(reader.name) is reading the cover…")
            do {
                let (read, cost) = try await reader.read(photos, format: evidence.format)
                facts = read
                aiCost += cost
            } catch {
                // One helper failing (no signal, free limit used up) shouldn't stop the next.
                readerError = error.localizedDescription
                continue
            }
            anyRead = true
            usedAI = true
            helpedBy.append(reader.name)
            evidence.merge(facts, overriding: i > 0)
            progress?("Searching Discogs for what \(reader.name) read…")
            try await search()
        }
        if anyRead { readerError = nil }
        if readerNext && ranked.isEmpty {
            progress?("Trying the text the phone read…")
            try await search()
        }
        return step()
    }

    /// Owner typed details (no AI, or AI found nothing).
    public func addDetails(_ facts: ItemFacts) async throws -> IdentifyStep {
        evidence.merge(facts)
        try await search()
        return step()
    }

    /// Answer to a `.choose` question; nil value = "not sure".
    public func answer(_ attribute: Attribute, value: String?) async throws -> IdentifyStep {
        if let value {
            if attribute == .country {
                evidence.country = value
                try await search()           // re-query text searches with the country filter
            } else {
                evidence.constraints.append(Constraint(attribute, value))
            }
        } else {
            evidence.skipped.insert(attribute)
        }
        rerank()
        return step()
    }

    /// Typed runout text, plus anything the phone read from a runout photo. Empty = "can't read it".
    public func answerRunout(_ text: String, ocr: String = "") async throws -> IdentifyStep {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty && ocr.isEmpty {
            evidence.runoutSkipped = true
        } else {
            if !typed.isEmpty { evidence.matrix.append(typed) }
            if !ocr.isEmpty { evidence.ocrText += "\n" + ocr }
            // Make sure the contenders carry their full identifier lists (free Discogs calls).
            for c in Matcher.contenders(ranked).prefix(10) where !detailsFetched.contains(c.id) {
                detailsFetched.insert(c.id)
                if let values = try? await discogs.identifierValues(c.id), var cand = pool[c.id] {
                    cand.identifiers = Array(Set(cand.identifiers + values))
                    pool[c.id] = cand
                }
            }
        }
        rerank()
        return step()
    }

    // MARK: Internals

    private func step() -> IdentifyStep {
        if ranked.isEmpty { return .needDetails }
        let confident = Matcher.isConfident(ranked)
        return .candidates(ranked: Array(ranked.prefix(25)), confident: confident,
                           question: confident ? nil : Matcher.nextQuestion(ranked, evidence: evidence))
    }

    private func rerank() {
        ranked = Matcher.rank(Array(pool.values), evidence: evidence)
    }

    /// Most specific search first; stop at the first that returns anything.
    static func hasLetters(_ catno: String) -> Bool { catno.contains(where: \.isLetter) }

    /// A text-search hit fits when the artist and title that were read (or typed) are in it.
    static func fits(_ c: Candidate, _ e: Evidence) -> Bool {
        let artist = e.artist ?? "", title = e.title ?? ""
        if !title.isEmpty { return Recommender.plausible(c, seen: SeenItem(artist: artist, title: title)) }
        guard !artist.isEmpty else { return true }
        let parts = Recommender.nameParts(artist)
        let hitArtist = Text.tokens(c.title.components(separatedBy: " - ").first ?? "", dropStopwords: false)
        return ([parts.main] + [parts.roman].compactMap { $0 }).contains { name in
            let names = Text.artistTokens(name)
            return names.isEmpty || Text.coverage(names, in: hitArtist) >= (names.count <= 2 ? 1 : 0.67)
        }
    }

    private func search(coverGuesses: Bool = true) async throws {
        let e = evidence
        let fmt = e.format.discogsName
        var queries: [[String: String]] = []
        for b in e.barcodes { queries.append(["barcode": b]) }
        for c in e.catnos {
            var q = ["catno": c]
            if let l = e.label { q["label"] = l }
            queries.append(q)
            // A bare number ("5762" off an MFP sleeve) matches dozens of unrelated records on
            // other labels: only search it on its own when it has letters too.
            if e.label != nil, Self.hasLetters(c) { queries.append(["catno": c]) }
        }
        if let t = e.title {
            var q = ["release_title": t]
            if let a = e.artist { q["artist"] = a }
            if let fmt { q["format"] = fmt }
            if let c = e.country { q["country"] = c }
            queries.append(q)
            if e.country != nil { q["country"] = nil; queries.append(q) }
        } else if let a = e.artist {
            var q = ["artist": a]
            if let fmt { q["format"] = fmt }
            queries.append(q)
        }
        // Typed or read words that don't match Discogs' exact names ("Sammi" for "Sammi Cheng"):
        // a keyword search, in the format first, then any format.
        let words = [e.artist, e.title].compactMap { $0 }.joined(separator: " ")
        if !words.isEmpty {
            if let fmt { queries.append(["q": words, "format": fmt]) }
            queries.append(["q": words])
        }

        var found: [Candidate] = []
        var seen = Set<[String: String]>()
        for q in queries where !seen.contains(q) {
            seen.insert(q)
            found = try await discogs.searchCandidates(q)
            // Text searches are fuzzy: Discogs returns its best guess even when nothing fits.
            // "Jung Kook - Golden" came back as "BTS - Proof". Keep only hits the words back up.
            if q["barcode"] == nil && (q["catno"] == nil || !Self.hasLetters(q["catno"]!)) { found = found.filter { Self.fits($0, e) } }
            if !found.isEmpty { break }
        }

        // Nothing structured to go on (e.g. just a front cover): search on the cover's own
        // text. Guesses can hit unrelated releases, so keep only results the cover backs up.
        if coverGuesses, found.isEmpty, e.title == nil, e.artist == nil, !e.ocrText.isEmpty {
            var guesses: [[String: String]] = CoverText.catnoGuesses(e.ocrText)
                .filter { g in !e.catnos.contains(g) }.map { ["catno": $0] }
            for text in CoverText.queries(e.ocrText) {
                var q = ["q": text]
                if let fmt { q["format"] = fmt }
                guesses.append(q)
            }
            for q in guesses where !seen.contains(q) {
                seen.insert(q)
                let hits = try await discogs.searchCandidates(q).filter { c in
                    CoverText.overlap(c, ocr: e.ocrText) >= 0.75
                        || c.catnos.contains { Norm.key($0).count >= 4 && Norm.key(e.ocrText).contains(Norm.key($0)) }
                }
                if !hits.isEmpty { found = hits; break }
            }
        }
        if !found.isEmpty {
            // Keep identifiers we already fetched for releases seen before.
            for c in found {
                if let old = pool[c.id] {
                    var merged = c
                    merged.identifiers = Array(Set(c.identifiers + old.identifiers))
                    pool[c.id] = merged
                } else {
                    pool[c.id] = c
                }
            }
        }
        rerank()
    }
}
