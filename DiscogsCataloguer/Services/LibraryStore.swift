import Foundation
import Observation
import CatalogCore

/// The owner's Discogs collection and wantlist, cached on the phone so in-store checks
/// work without signal. Syncing is free (Discogs API).
@MainActor
@Observable
final class LibraryStore {
    private(set) var library = Library()
    private(set) var index = LibraryIndex([])
    private(set) var profile = TasteProfile([])
    private(set) var stats = CrateStats([])
    private(set) var syncing = false
    private(set) var progress = ""
    private(set) var lastError: String?

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("library.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(Library.self, from: data) {
            setLibrary(saved, save: false)
        }
    }

    var isEmpty: Bool { library.items.isEmpty }

    var statusLine: String {
        guard let date = library.syncedAt else { return "Collection not downloaded yet" }
        let ago = date.formatted(.relative(presentation: .named))
        return "\(library.collectionCount) in collection · \(library.wantlistCount) wanted · updated \(ago)"
    }

    /// Re-download if older than 12 hours (or never downloaded) and the account is connected.
    func syncIfStale(_ settings: AppSettings) async {
        guard settings.isConfigured, !syncing else { return }
        let stale = library.syncedAt.map { Date().timeIntervalSince($0) > 12 * 3600 } ?? true
        if stale || library.username != settings.username { await sync(settings) }
    }

    func sync(_ settings: AppSettings) async {
        guard settings.isConfigured, !syncing else { return }
        syncing = true
        lastError = nil
        progress = "Downloading your collection…"
        defer { syncing = false; progress = "" }
        do {
            let lib = try await settings.discogs().library(username: settings.username) { loaded, _ in
                Task { @MainActor in self.progress = "Downloaded \(loaded) items…" }
            }
            setLibrary(lib, save: true)
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Keep the cache current after adding something from this app.
    func recordAdded(_ summary: ReleaseSummary, kind: DiscogsItem.Kind = .collection) {
        var lib = library
        lib.items.append(DiscogsItem(kind: kind, releaseId: summary.id, masterId: summary.masterId,
                                     artist: summary.artists, title: summary.title, year: summary.year,
                                     formats: summary.formats.flatMap { $0.components(separatedBy: ", ") },
                                     catnos: summary.labels.compactMap { $0.components(separatedBy: " – ").last },
                                     thumb: summary.thumbURL?.absoluteString,
                                     labels: summary.labels.compactMap { $0.components(separatedBy: " – ").first },
                                     genres: summary.genres, styles: summary.styles,
                                     added: Date.now.formatted(.iso8601)))
        setLibrary(lib, save: true)
    }

    private func setLibrary(_ lib: Library, save: Bool) {
        library = lib
        index = LibraryIndex(lib.items)
        profile = TasteProfile(lib.items)
        stats = CrateStats(lib.items)
        if save, let data = try? JSONEncoder().encode(lib) { try? data.write(to: fileURL, options: .atomic) }
    }
}
