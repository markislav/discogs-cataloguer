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
}

public struct DiscogsField: Identifiable, Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let type: String          // "dropdown" | "textarea"
    public let options: [String]
    public let isPublic: Bool
}

/// Compact release details used by the UI.
public struct ReleaseSummary: Identifiable, Hashable, Sendable {
    public let id: Int
    public let title: String
    public let artists: String
    public let year: Int?
    public let country: String?
    public let labels: [String]          // "Label – CATNO"
    public let formats: [String]         // "Vinyl, LP, Album, Reissue"
    public let identifiers: [String]     // "Matrix / Runout (Side A): XYZ-1"
    public let coverURL: URL?
    public let thumbURL: URL?
    public var webURL: URL { URL(string: "https://www.discogs.com/release/\(id)")! }
}

/// Discogs API client authenticated with a personal access token (Settings → Developers on discogs.com).
public actor DiscogsClient {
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

    /// GET /database/search (type=release). Returns trimmed results for the model.
    public func search(_ params: [String: String], page: Int = 1) async throws -> JSONValue {
        var q = params
        q["type"] = q["type"] ?? "release"
        q["per_page"] = "25"
        q["page"] = String(page)
        let raw = try await request("GET", "/database/search", query: q)
        let results = raw["results"]?.array ?? []
        return [
            "total_results": .num(raw["pagination"]?["items"]?.int),
            "results": .array(results.map(Self.trimSearchResult)),
        ]
    }

    public func rawRelease(_ id: Int) async throws -> JSONValue {
        if let cached = releaseCache[id] { return cached }
        let r = try await request("GET", "/releases/\(id)")
        releaseCache[id] = r
        return r
    }

    /// Release detail trimmed to the fields that distinguish pressings.
    public func releaseForModel(_ id: Int) async throws -> JSONValue {
        Self.trimRelease(try await rawRelease(id))
    }

    public func releaseSummary(_ id: Int) async throws -> ReleaseSummary {
        Self.summary(try await rawRelease(id))
    }

    /// GET /masters/{id}/versions with optional format / country filters.
    public func masterVersions(_ masterId: Int, format: String?, country: String?, page: Int = 1) async throws -> JSONValue {
        var q: [String: String] = ["per_page": "100", "page": String(page)]
        if let format { q["format"] = format }
        if let country { q["country"] = country }
        let raw = try await request("GET", "/masters/\(masterId)/versions", query: q)
        let versions = (raw["versions"]?.array ?? []).map { v -> JSONValue in
            [
                "release_id": .num(v["id"]?.int),
                "title": .str(v["title"]?.string),
                "label": .str(v["label"]?.string),
                "catno": .str(v["catno"]?.string),
                "country": .str(v["country"]?.string),
                "released": .str(v["released"]?.string),
                "format": .str(v["format"]?.string),
                "major_formats": .strs(v["major_formats"]?.stringArray ?? []),
            ]
        }
        return [
            "total_versions": .num(raw["pagination"]?["items"]?.int),
            "page": .num(page),
            "pages": .num(raw["pagination"]?["pages"]?.int),
            "versions": .array(versions),
        ]
    }

    // MARK: User / collection

    public func identity() async throws -> String {
        let r = try await request("GET", "/oauth/identity")
        guard let name = r["username"]?.string else { throw DiscogsError.notSignedIn }
        return name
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

    public func setField(username: String, folderId: Int, releaseId: Int, instanceId: Int, fieldId: Int, value: String) async throws {
        _ = try await request("POST",
                              "/users/\(username)/collection/folders/\(max(folderId, 1))/releases/\(releaseId)/instances/\(instanceId)/fields/\(fieldId)",
                              query: ["value": value])
    }

    // MARK: Trimming (pure, testable)

    static func trimSearchResult(_ r: JSONValue) -> JSONValue {
        [
            "release_id": .num(r["id"]?.int),
            "master_id": .num(r["master_id"]?.int),
            "title": .str(r["title"]?.string),
            "country": .str(r["country"]?.string),
            "year": .str(r["year"]?.string),
            "format": .strs(r["format"]?.stringArray ?? []),
            "label": JSONValue.strs(Array((r["label"]?.stringArray ?? []).prefix(4))),
            "catno": .str(r["catno"]?.string),
            "barcode": JSONValue.strs(Array((r["barcode"]?.stringArray ?? []).prefix(12))),
        ]
    }

    static func trimRelease(_ r: JSONValue) -> JSONValue {
        let artists = (r["artists"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", ")
        let labels: [JSONValue] = (r["labels"]?.array ?? []).map {
            ["name": .str($0["name"]?.string), "catno": .str($0["catno"]?.string)]
        }
        let companies: [JSONValue] = (r["companies"]?.array ?? []).prefix(15).map {
            ["role": .str($0["entity_type_name"]?.string), "name": .str($0["name"]?.string)]
        }
        let formats: [JSONValue] = (r["formats"]?.array ?? []).map {
            ["name": .str($0["name"]?.string),
             "qty": .str($0["qty"]?.string),
             "descriptions": .strs($0["descriptions"]?.stringArray ?? []),
             "text": .str($0["text"]?.string)]
        }
        let identifiers: [JSONValue] = (r["identifiers"]?.array ?? []).map {
            ["type": .str($0["type"]?.string),
             "value": .str($0["value"]?.string),
             "description": .str($0["description"]?.string)]
        }
        let tracks: [JSONValue] = (r["tracklist"]?.array ?? []).prefix(40).map {
            .string([$0["position"]?.string, $0["title"]?.string, $0["duration"]?.string]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "))
        }
        var notes = r["notes"]?.string ?? ""
        if notes.count > 800 { notes = String(notes.prefix(800)) + "…" }
        return [
            "release_id": .num(r["id"]?.int),
            "master_id": .num(r["master_id"]?.int),
            "title": .str(r["title"]?.string),
            "artists": .string(artists),
            "country": .str(r["country"]?.string),
            "released": .str(r["released"]?.string),
            "labels": .array(labels),
            "formats": .array(formats),
            "identifiers": .array(identifiers),
            "companies": .array(companies),
            "tracklist": .array(tracks),
            "notes": .string(notes),
            "data_quality": .str(r["data_quality"]?.string),
        ]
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
        return ReleaseSummary(
            id: r["id"]?.int ?? 0,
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
    }
}
