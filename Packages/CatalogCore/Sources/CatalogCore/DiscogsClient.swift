import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum DiscogsError: LocalizedError, Equatable {
    case missingToken
    case notSignedIn
    case http(status: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .missingToken: return "No Discogs personal access token is set. Add one in Settings."
        case .notSignedIn: return "Discogs username unknown. Verify your token in Settings."
        case let .http(status, message): return "Discogs error \(status): \(message)"
        }
    }
}

public struct DiscogsFolder: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let count: Int

    public init(id: Int, name: String, count: Int) {
        self.id = id; self.name = name; self.count = count
    }
}

public struct DiscogsField: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let type: String          // "dropdown" | "textarea"
    public let options: [String]
    public let isPublic: Bool

    public init(id: Int, name: String, type: String, options: [String], isPublic: Bool) {
        self.id = id; self.name = name; self.type = type; self.options = options; self.isPublic = isPublic
    }
}

/// Compact release details used by the UI.
public struct ReleaseSummary: Identifiable, Hashable, Sendable {
    public let id: Int
    public let masterId: Int?
    public let title: String
    public let artists: String
    public let year: Int?
    public let country: String?
    public let labels: [String]          // "Label – CATNO"
    public let formats: [String]         // "Vinyl, LP, Album, Reissue"
    public let identifiers: [String]     // "Matrix / Runout (Side A): XYZ-1"
    public let coverURL: URL?
    public let thumbURL: URL?
    public var genres: [String] = []
    public var styles: [String] = []
    /// The playable tracks, with lengths when Discogs has them.
    public var tracks: [Track] = []
    public var webURL: URL { URL(string: "https://www.discogs.com/release/\(id)")! }
}

/// Discogs API client authenticated with a personal access token (Settings → Developers on discogs.com).
public actor DiscogsClient {
    /// One budget for the whole app, however many clients are made: Discogs allows 60 a minute.
    // Discogs counts a rolling minute: a burst of 8 plus 0.85 a second stays under 60 in any minute,
    // so a 50-record listing doesn't run into refusals part way.
    static let limiter = RateLimiter(capacity: 8, perSecond: 0.85)

    public let token: String
    public let userAgent: String
    let base = URL(string: "https://api.discogs.com")!
    let transport: HTTPTransport
    private var releaseCache: [Int: JSONValue] = [:]

    public init(token: String, userAgent: String = "DiscogsCataloguer/1.0 +https://github.com", transport: HTTPTransport = URLSessionTransport()) {
        self.token = token
        self.userAgent = userAgent
        self.transport = transport
    }

    // MARK: Low level

    func request(_ method: String, _ path: String, query: [String: String] = [:], body: JSONValue? = nil) async throws -> JSONValue {
        guard !token.isEmpty else { throw DiscogsError.missingToken }
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        let items = query.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        if !items.isEmpty { comps.queryItems = items }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.discogs.v2.discogs+json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try body.data()
        }

        var attempt = 0
        while true {
            await Self.limiter.take()
            let (data, resp) = try await transport.send(req)
            if resp.statusCode == 429 && attempt < 4 {        // 60 req/min when authenticated
                attempt += 1
                await sleepSeconds(Double(attempt) * 5)
                continue
            }
            guard (200..<300).contains(resp.statusCode) else {
                let msg = (try? JSONValue.parse(data))?["message"]?.string ?? String(decoding: data, as: UTF8.self)
                throw DiscogsError.http(status: resp.statusCode, message: msg)
            }
            if data.isEmpty { return .null }
            return try JSONValue.parse(data)
        }
    }

    // MARK: Database

    /// GET /database/search (type=release), parsed into candidates.
    public func searchCandidates(_ params: [String: String]) async throws -> [Candidate] {
        var q = params
        q["type"] = "release"
        q["per_page"] = q["per_page"] ?? "50"
        let raw = try await request("GET", "/database/search", query: q)
        return (raw["results"]?.array ?? []).compactMap(Self.candidate)
    }

    /// All identifier values (barcode, matrix/runout, …) of a release.
    public func identifierValues(_ releaseId: Int) async throws -> [String] {
        (try await rawRelease(releaseId))["identifiers"]?.array?.compactMap { $0["value"]?.string } ?? []
    }

    public func rawRelease(_ id: Int) async throws -> JSONValue {
        if let cached = releaseCache[id] { return cached }
        let r = try await request("GET", "/releases/\(id)")
        releaseCache[id] = r
        return r
    }

    public func releaseSummary(_ id: Int) async throws -> ReleaseSummary {
        Self.summary(try await rawRelease(id))
    }

    // MARK: User / collection

    /// Every release in the user's collection (folder 0 = All) and wantlist, 100 per request.
    /// `progress` gets (loaded, total).
    public func library(username: String, progress: @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> Library {
        var items: [DiscogsItem] = []
        for (path, key, kind) in [("/users/\(username)/collection/folders/0/releases", "releases", DiscogsItem.Kind.collection),
                                  ("/users/\(username)/wants", "wants", DiscogsItem.Kind.wantlist)] {
            var page = 1
            var pages = 1
            repeat {
                let r = try await request("GET", path, query: ["per_page": "100", "page": String(page)])
                pages = r["pagination"]?["pages"]?.int ?? 1
                items += (r[key]?.array ?? []).compactMap { Self.libraryItem($0, kind: kind) }
                progress(items.count, max(items.count, r["pagination"]?["items"]?.int ?? items.count))
                page += 1
            } while page <= pages
        }
        return Library(username: username, items: items, syncedAt: Date(), version: Library.currentVersion)
    }

    /// Every vinyl release of an album (Discogs "master"), as candidates. `artist` goes into each
    /// title ("Artist - Title"), which the versions list leaves out. One request, up to 100 versions.
    public func masterVersions(_ masterId: Int, artist: String) async throws -> [Candidate] {
        let r = try await request("GET", "/masters/\(masterId)/versions",
                                  query: ["per_page": "100", "format": "Vinyl", "sort": "released"])
        return (r["versions"]?.array ?? []).compactMap { Self.version($0, artist: artist, masterId: masterId) }
    }

    public func identity() async throws -> String {
        let r = try await request("GET", "/oauth/identity")
        guard let name = r["username"]?.string else { throw DiscogsError.notSignedIn }
        return name
    }

    /// Discogs' estimate of what the collection is worth, as formatted prices in her currency
    /// ("A$12,345.67"). Only the owner can see it.
    public func collectionValue(username: String) async throws -> CollectionValue {
        let r = try await request("GET", "/users/\(username)/collection/value")
        return CollectionValue(minimum: r["minimum"]?.string ?? "", median: r["median"]?.string ?? "",
                               maximum: r["maximum"]?.string ?? "")
    }

    /// The cheapest copy for sale on Discogs right now, in her currency, and how many are listed.
    /// (A typical price is only given to seller accounts, so this is the honest benchmark.)
    public func marketPrice(releaseId: Int) async throws -> MarketPrice {
        let r = try await request("GET", "/marketplace/stats/\(releaseId)")
        return MarketPrice(lowest: r["lowest_price"]?["value"]?.double,
                           currency: r["lowest_price"]?["currency"]?.string ?? "",
                           forSale: r["num_for_sale"]?.int ?? 0, checked: .now)
    }

    public func folders(username: String) async throws -> [DiscogsFolder] {
        let r = try await request("GET", "/users/\(username)/collection/folders")
        return (r["folders"]?.array ?? []).compactMap {
            guard let id = $0["id"]?.int, let name = $0["name"]?.string else { return nil }
            return DiscogsFolder(id: id, name: name, count: $0["count"]?.int ?? 0)
        }
    }

    public func fields(username: String) async throws -> [DiscogsField] {
        let r = try await request("GET", "/users/\(username)/collection/fields")
        return (r["fields"]?.array ?? []).compactMap {
            guard let id = $0["id"]?.int, let name = $0["name"]?.string else { return nil }
            return DiscogsField(id: id, name: name, type: $0["type"]?.string ?? "textarea",
                                options: $0["options"]?.stringArray ?? [], isPublic: $0["public"]?.bool ?? false)
        }
    }

    /// Number of copies of this release already in the user's collection.
    public func ownedCopies(username: String, releaseId: Int) async throws -> Int {
        do {
            let r = try await request("GET", "/users/\(username)/collection/releases/\(releaseId)")
            return r["releases"]?.array?.count ?? 0
        } catch DiscogsError.http(status: 404, _) {
            return 0
        }
    }

    /// Adds the release to a folder (folder 1 = "Uncategorized"; folder 0 "All" is not allowed).
    /// Returns the new instance id.
    @discardableResult
    public func addToCollection(username: String, folderId: Int, releaseId: Int) async throws -> Int {
        let r = try await request("POST", "/users/\(username)/collection/folders/\(max(folderId, 1))/releases/\(releaseId)")
        return r["instance_id"]?.int ?? 0
    }

    /// PUT /users/{username}/wants/{release_id}
    public func addToWantlist(username: String, releaseId: Int) async throws {
        _ = try await request("PUT", "/users/\(username)/wants/\(releaseId)")
    }

    public func setField(username: String, folderId: Int, releaseId: Int, instanceId: Int, fieldId: Int, value: String) async throws {
        _ = try await request("POST",
                              "/users/\(username)/collection/folders/\(max(folderId, 1))/releases/\(releaseId)/instances/\(instanceId)/fields/\(fieldId)",
                              query: ["value": value])
    }

    // MARK: Parsing (pure, testable)

    static func candidate(_ r: JSONValue) -> Candidate? {
        guard let id = r["id"]?.int else { return nil }
        let catnos = (r["catno"]?.string ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.lowercased() != "none" }
        return Candidate(id: id,
                         title: r["title"]?.string ?? "",
                         country: r["country"]?.string ?? "",
                         year: r["year"]?.string ?? "",
                         formats: r["format"]?.stringArray ?? [],
                         labels: r["label"]?.stringArray ?? [],
                         catnos: catnos,
                         identifiers: r["barcode"]?.stringArray ?? [],
                         thumbURL: r["thumb"]?.string.flatMap { $0.isEmpty ? nil : URL(string: $0) })
            .withMaster(r["master_id"]?.int.flatMap { $0 > 0 ? $0 : nil })
            .withDetails(genres: r["genre"]?.stringArray ?? [], styles: r["style"]?.stringArray ?? [],
                         have: r["community"]?["have"]?.int, want: r["community"]?["want"]?.int)
    }

    static func version(_ v: JSONValue, artist: String, masterId: Int) -> Candidate? {
        guard let id = v["id"]?.int else { return nil }
        let title = v["title"]?.string ?? ""
        let formats = (v["major_formats"]?.stringArray ?? [])
            + (v["format"]?.string ?? "").components(separatedBy: ", ").filter { !$0.isEmpty }
        let community = v["stats"]?["community"]
        return Candidate(id: id,
                         title: artist.isEmpty ? title : "\(artist) - \(title)",
                         country: v["country"]?.string ?? "",
                         year: String((v["released"]?.string ?? "").prefix(4)),
                         formats: formats,
                         labels: [v["label"]?.string].compactMap { $0 },
                         catnos: (v["catno"]?.string ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty && $0.lowercased() != "none" },
                         identifiers: [],
                         thumbURL: v["thumb"]?.string.flatMap { $0.isEmpty ? nil : URL(string: $0) })
            .withMaster(masterId)
            .withDetails(genres: [], styles: [], have: community?["in_collection"]?.int, want: community?["in_wantlist"]?.int)
    }

    static func libraryItem(_ r: JSONValue, kind: DiscogsItem.Kind) -> DiscogsItem? {
        let b = r["basic_information"] ?? r
        guard let id = b["id"]?.int ?? r["id"]?.int else { return nil }
        // The free text holds the vinyl colour ("Translucent 'Beer Bottle'").
        let formats = (b["formats"]?.array ?? []).flatMap { f in
            [f["name"]?.string].compactMap { $0 } + (f["descriptions"]?.stringArray ?? [])
                + [f["text"]?.string].compactMap { $0 }.filter { !$0.isEmpty }
        }
        return DiscogsItem(kind: kind, releaseId: id,
                           masterId: b["master_id"]?.int.flatMap { $0 > 0 ? $0 : nil },
                           artist: (b["artists"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", "),
                           title: b["title"]?.string ?? "",
                           year: b["year"]?.int.flatMap { $0 > 0 ? $0 : nil },
                           formats: formats,
                           catnos: (b["labels"]?.array ?? []).compactMap { $0["catno"]?.string }.filter { $0.lowercased() != "none" },
                           thumb: b["thumb"]?.string.flatMap { $0.isEmpty ? nil : $0 },
                           labels: (b["labels"]?.array ?? []).compactMap { $0["name"]?.string },
                           genres: b["genres"]?.stringArray ?? [],
                           styles: b["styles"]?.stringArray ?? [],
                           added: r["date_added"]?.string,
                           // Discogs gives a spacer image when a release has no cover.
                           cover: b["cover_image"]?.string.flatMap { $0.isEmpty || $0.contains("spacer.gif") ? nil : $0 })
    }

    static func summary(_ r: JSONValue) -> ReleaseSummary {
        let labels = (r["labels"]?.array ?? []).map { l in
            [l["name"]?.string, l["catno"]?.string].compactMap { $0 }.joined(separator: " – ")
        }
        let formats = (r["formats"]?.array ?? []).map { f -> String in
            var parts = [f["name"]?.string ?? "?"]
            if let q = f["qty"]?.string, q != "1" { parts[0] = "\(q) × \(parts[0])" }
            parts += f["descriptions"]?.stringArray ?? []
            if let t = f["text"]?.string, !t.isEmpty { parts.append(t) }
            return parts.joined(separator: ", ")
        }
        let identifiers = (r["identifiers"]?.array ?? []).map { i -> String in
            let type = i["type"]?.string ?? "?"
            let desc = i["description"]?.string.map { " (\($0))" } ?? ""
            return "\(type)\(desc): \(i["value"]?.string ?? "")"
        }
        let images = r["images"]?.array ?? []
        let primary = images.first { $0["type"]?.string == "primary" } ?? images.first
        var summary = ReleaseSummary(
            id: r["id"]?.int ?? 0,
            masterId: r["master_id"]?.int.flatMap { $0 > 0 ? $0 : nil },
            title: r["title"]?.string ?? "Unknown",
            artists: (r["artists"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", "),
            year: r["year"]?.int.flatMap { $0 > 0 ? $0 : nil },
            country: r["country"]?.string,
            labels: labels,
            formats: formats,
            identifiers: identifiers,
            coverURL: primary?["uri"]?.string.flatMap(URL.init(string:)),
            thumbURL: (r["thumb"]?.string ?? primary?["uri150"]?.string).flatMap(URL.init(string:))
        )
        summary.genres = r["genres"]?.stringArray ?? []
        summary.styles = r["styles"]?.stringArray ?? []
        summary.tracks = Tracklist.parse(r)
        return summary
    }
}

public struct CollectionValue: Sendable, Equatable {
    public let minimum: String
    public let median: String
    public let maximum: String
    public init(minimum: String, median: String, maximum: String) {
        self.minimum = minimum; self.median = median; self.maximum = maximum
    }
}

public struct MarketPrice: Sendable, Codable, Equatable {
    public var lowest: Double?
    public var currency: String
    public var forSale: Int
    public var checked: Date
    public init(lowest: Double?, currency: String, forSale: Int, checked: Date) {
        self.lowest = lowest; self.currency = currency; self.forSale = forSale; self.checked = checked
    }
    /// Prices move slowly; a week-old answer is still a fair benchmark.
    public var isFresh: Bool { Date.now.timeIntervalSince(checked) < 7 * 24 * 3600 }
}
