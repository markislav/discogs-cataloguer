import Foundation
import Observation
import CatalogCore

/// The owner's Discogs collection and wantlist, cached on the phone so in-store checks
/// work without signal. Syncing is free (Discogs API).
@MainActor
@Observable
final class LibraryStore {
    private(set) var library = Library() {
        didSet {
            var owned: [Int: DiscogsItem] = [:]
            for item in library.items where item.kind == .collection && owned[item.releaseId] == nil { owned[item.releaseId] = item }
            ownedById = owned
        }
    }
    private var ownedById: [Int: DiscogsItem] = [:]

    /// One of her records by release, or nil when she doesn't own it.
    func ownedItem(_ releaseId: Int) -> DiscogsItem? { ownedById[releaseId] }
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

    /// True once the copy saved on the phone has been read (or there wasn't one).
    private(set) var loaded = false

    init() {}

    /// Reads the saved collection off the main thread, so the app draws straight away.
    func loadSaved() async {
        if let loadTask { return await loadTask.value }
        let task = Task { await readSaved() }
        loadTask = task
        await task.value
    }
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    private func readSaved() async {
        let url = fileURL
        let built = await Task.detached(priority: .userInitiated) { () -> (Library, LibraryIndex, TasteProfile, CrateStats)? in
            guard let data = try? Data(contentsOf: url), let lib = try? JSONDecoder().decode(Library.self, from: data) else {
                return nil
            }
            return (lib, LibraryIndex(lib.items), TasteProfile(lib.items), CrateStats(lib.items))
        }.value
        if let (lib, index, profile, stats) = built {
            library = lib; self.index = index; self.profile = profile; self.stats = stats
            SplashCovers.remember(from: lib.items, stats: stats)
        }
        loaded = true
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
        // An older download is missing things the app now uses (vinyl colours): fetch it again.
        let stale = library.syncedAt.map { Date().timeIntervalSince($0) > 12 * 3600 } ?? true
            || (library.version ?? 1) < Library.currentVersion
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

    /// The new collection shows straight away; the index, taste and stats are worked out off the
    /// main thread (1,000+ records), so a refresh never freezes whatever she's tapping.
    private func setLibrary(_ lib: Library, save: Bool) {
        library = lib
        generation += 1
        let mine = generation
        let url = fileURL
        Task {
            let built = await Task.detached(priority: .userInitiated) { () -> (LibraryIndex, TasteProfile, CrateStats) in
                if save, let data = try? JSONEncoder().encode(lib) { try? data.write(to: url, options: .atomic) }
                return (LibraryIndex(lib.items), TasteProfile(lib.items), CrateStats(lib.items))
            }.value
            // A newer change has come in meanwhile: let that one win.
            guard mine == generation else { return }
            (index, profile, stats) = built
            SplashCovers.remember(from: lib.items, stats: built.2)
        }
    }
    @ObservationIgnored private var generation = 0
}

/// The sleeves flipped through when the app opens: one album each from her most-owned artists,
/// kept in UserDefaults so they're ready before the collection has loaded.
enum SplashCovers {
    struct Cover: Codable, Hashable { let url: String; let title: String }
    private static let key = "splashCovers"
    /// Records that are in the collection but aren't hers to show off.
    private static let skipArtists: Set<String> = ["t.a.t.u."]

    static var saved: [Cover] {
        (UserDefaults.standard.data(forKey: key)).flatMap { try? JSONDecoder().decode([Cover].self, from: $0) } ?? []
    }

    static func remember(from items: [DiscogsItem], stats: CrateStats) {
        var covers: [Cover] = []
        for artist in stats.topArtists where !skipArtists.contains(artist.name.lowercased()) {
            let theirs = CrateStats.items(items, matching: .artist(artist.name)).filter { !($0.largeCover ?? "").isEmpty }
            // Full size: a sleeve is 230 points wide, and a 150 px thumbnail goes soft at that size.
            if let pick = theirs.randomElement(), let url = pick.largeCover {
                covers.append(Cover(url: url, title: pick.displayTitle))
            }
            if covers.count == 7 { break }
        }
        if let data = try? JSONEncoder().encode(covers.shuffled()) { UserDefaults.standard.set(data, forKey: key) }
        // Fetch them now so the next opening flips through sharp covers, not placeholders.
        let urls = covers.compactMap { URL(string: $0.url) }
        Task.detached(priority: .background) { for url in urls { _ = await CoverCache.shared.image(for: url) } }
    }
}
