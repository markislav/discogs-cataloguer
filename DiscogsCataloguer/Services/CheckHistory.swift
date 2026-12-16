import Foundation
import Network
import UIKit

/// Whether the phone can reach the internet right now.
@MainActor
@Observable
final class Connectivity {
    private(set) var isOnline = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "connectivity"))
    }
}

/// Recent shelf checks, kept on the phone so they survive the app closing. Checks made with
/// no signal are matched against the collection straight away and finish their Discogs
/// lookups once the phone is back online.
@MainActor
@Observable
final class CheckHistory {
    private(set) var sessions: [ShelfSession] = []
    static let limit = 10

    /// Checks that finished in the background and haven't been looked at.
    var unseenCount: Int { sessions.filter(\.finishedWhileAway).count }
    var waitingCount: Int { sessions.filter(\.waitingForSignal).count }

    @ObservationIgnored private var resuming = false
    @ObservationIgnored private let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Checks", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private struct Meta: Codable, Sendable {
        var id: UUID
        var createdAt: Date
        var summary: String
        var waiting: Bool
        var finishedWhileAway: Bool
        var photoCount: Int
    }

    init() {}
    @ObservationIgnored private var loaded = false

    func add(_ session: ShelfSession) {
        watch(session)
        sessions.insert(session, at: 0)
        for old in sessions.dropFirst(Self.limit) {
            try? FileManager.default.removeItem(at: folder(for: old.id))
        }
        sessions = Array(sessions.prefix(Self.limit))
        save(session)
    }

    func remove(_ session: ShelfSession) {
        sessions.removeAll { $0 === session }
        try? FileManager.default.removeItem(at: folder(for: session.id))
    }

    func clear() {
        for session in sessions { try? FileManager.default.removeItem(at: folder(for: session.id)) }
        sessions = []
    }

    /// Finish any checks that were waiting for signal, one at a time (Discogs allows 60 requests a minute).
    func resumeWaiting(store: LibraryStore, settings: AppSettings) async {
        guard !resuming, settings.isConfigured, !store.isEmpty else { return }
        resuming = true
        defer { resuming = false }
        for session in sessions where session.waitingForSignal {
            await session.resume(store: store, settings: settings)
        }
    }

    // MARK: Saving

    private func watch(_ session: ShelfSession) {
        session.onSave = { [weak self] s in self?.save(s) }
    }

    private func folder(for id: UUID) -> URL { folder.appendingPathComponent(id.uuidString, isDirectory: true) }

    private func save(_ session: ShelfSession) {
        // A finished check that read nothing isn't worth keeping in the list.
        if session.readNothing {
            remove(session)
            return
        }
        let dir = folder(for: session.id)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let photos = session.allPhotos
        for (i, photo) in photos.enumerated() {
            let file = dir.appendingPathComponent("\(i).jpg")
            if !FileManager.default.fileExists(atPath: file.path) {
                try? photo.image.jpegData(compressionQuality: 0.85)?.write(to: file, options: .atomic)
            }
        }
        let meta = Meta(id: session.id, createdAt: session.createdAt, summary: session.summaryLine,
                        waiting: session.waitingForSignal, finishedWhileAway: session.finishedWhileAway,
                        photoCount: photos.count)
        if let data = try? JSONEncoder().encode(meta) {
            try? data.write(to: dir.appendingPathComponent("meta.json"), options: .atomic)
        }
        let results = dir.appendingPathComponent("results.json")
        if let saved = session.saved, let data = try? JSONEncoder().encode(saved) {
            try? data.write(to: results, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: results)
        }
    }

    /// Reads saved checks (photos included) off the main thread.
    func loadSaved() async {
        guard !loaded else { return }
        loaded = true
        let root = folder
        let found = await Task.detached(priority: .userInitiated) { () -> [(Meta, [UIImage], ShelfSession.Saved?)] in
            let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            var out: [(Meta, [UIImage], ShelfSession.Saved?)] = []
            for dir in dirs {
                guard let data = try? Data(contentsOf: dir.appendingPathComponent("meta.json")),
                      let meta = try? JSONDecoder().decode(Meta.self, from: data) else {
                    try? FileManager.default.removeItem(at: dir)
                    continue
                }
                // Checks from before empty ones were dropped: nothing to see, so tidy them away.
                if !meta.waiting, meta.summary.hasPrefix("Read 0 spines · 0 you have · 0 picks") {
                    try? FileManager.default.removeItem(at: dir)
                    continue
                }
                let photos = (0..<meta.photoCount).compactMap { i in
                    UIImage(contentsOfFile: dir.appendingPathComponent("\(i).jpg").path)
                }
                guard !photos.isEmpty else { try? FileManager.default.removeItem(at: dir); continue }
                let results = (try? Data(contentsOf: dir.appendingPathComponent("results.json")))
                    .flatMap { try? JSONDecoder().decode(ShelfSession.Saved.self, from: $0) }
                out.append((meta, photos, results))
            }
            return out
        }.value
        var restored: [ShelfSession] = []
        for (meta, images, results) in found {
            let photos = images.map { CapturedPhoto(label: "Shelf", image: $0) }
            let session = ShelfSession(restoring: meta.id, createdAt: meta.createdAt, photos: photos, summary: meta.summary,
                                       waiting: meta.waiting, finishedWhileAway: meta.finishedWhileAway, results: results)
            watch(session)
            restored.append(session)
        }
        // Checks started while loading stay at the top.
        let restoredSorted = restored.sorted { $0.createdAt > $1.createdAt }
        sessions = Array((sessions + restoredSorted).prefix(Self.limit))
    }
}
