import Foundation
import Observation
import UserNotifications
import CatalogCore

/// What's on the turntable right now.
struct NowPlaying: Codable, Equatable {
    var releaseId: Int
    var side: String
    /// When this side started (moved back by however far in the microphone heard it).
    var sideStarted: Date
    var heard: Bool
}

/// Her listening: what's playing, the log of what she's played, and her pick settings. Kept on the
/// phone (plays.json), so it works with no signal and nothing leaves the device.
@MainActor
@Observable
final class PlayLogStore {
    private(set) var plays: [Play] = []
    private(set) var nowPlaying: NowPlaying?
    /// Tracklists fetched so far, by release.
    private(set) var tracklists: [Int: [Track]] = [:]
    var lean: PickLean = .mix { didSet { save() } }
    private(set) var stylusCleaned: Date?
    /// When Crate started counting. Before this it knows nothing about what she played.
    private(set) var logStarted = Date()

    /// One store for the app and for the Flipped / Done buttons on the notification, which can
    /// arrive with the app in the background.
    static let shared = PlayLogStore()

    private struct Saved: Codable {
        var plays: [Play]
        var nowPlaying: NowPlaying?
        var tracklists: [Int: [Track]]?
        var lean: PickLean?
        var stylusCleaned: Date?
        var logStarted: Date?
    }

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("plays.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            plays = saved.plays
            nowPlaying = saved.nowPlaying
            tracklists = saved.tracklists ?? [:]
            lean = saved.lean ?? .mix
            stylusCleaned = saved.stylusCleaned
            logStarted = saved.logStarted ?? saved.plays.map(\.started).min() ?? Date()
        }
        save()
    }

    private func save() {
        let saved = Saved(plays: plays, nowPlaying: nowPlaying, tracklists: tracklists, lean: lean, stylusCleaned: stylusCleaned,
                          logStarted: logStarted)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: fileURL, options: .atomic) }
    }

    // MARK: Sides

    func sides(of releaseId: Int) -> [Side] { Tracklist.sides(tracklists[releaseId] ?? []) }

    var currentSide: Side? {
        guard let now = nowPlaying else { return nil }
        return sides(of: now.releaseId).first { $0.name == now.side }
    }

    /// The tracklist, from Discogs the first time and the phone after that.
    func loadTracks(_ releaseId: Int, settings: AppSettings) async {
        guard tracklists[releaseId] == nil, settings.isConfigured,
              let summary = try? await settings.discogs().releaseSummary(releaseId) else { return }
        tracklists[releaseId] = summary.tracks
        save()
    }

    // MARK: Playing

    /// Put a record on. `side` nil means its first side; `into` is how far into the side it already is.
    func start(_ releaseId: Int, side: String? = nil, into: TimeInterval = 0, heard: Bool = false, settings: AppSettings) async {
        finishSide()
        nowPlaying = NowPlaying(releaseId: releaseId, side: side ?? "", sideStarted: Date().addingTimeInterval(-into), heard: heard)
        save()
        await loadTracks(releaseId, settings: settings)
        if side == nil, let first = sides(of: releaseId).first, nowPlaying?.releaseId == releaseId {
            nowPlaying?.side = first.name
        }
        save()
        scheduleFlipReminder()
    }

    /// Turn it over: the side that was playing goes in the log, the next one starts now.
    func flip(to side: String? = nil) {
        guard let current = nowPlaying else { return }
        finishSide()
        let all = sides(of: current.releaseId).map(\.name)
        let next = side ?? all.firstIndex(of: current.side).map { all[($0 + 1) % max(all.count, 1)] } ?? current.side
        nowPlaying = NowPlaying(releaseId: current.releaseId, side: next, sideStarted: Date(), heard: current.heard)
        save()
        scheduleFlipReminder()
    }

    func stop() {
        finishSide()
        nowPlaying = nil
        save()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["flip"])
    }

    /// Log the side that's on, counted up to its real length when Discogs knows it.
    private func finishSide() {
        guard let now = nowPlaying else { return }
        var ended = Date()
        if let length = currentSide?.seconds {
            ended = min(ended, now.sideStarted.addingTimeInterval(TimeInterval(length)))
        }
        // A few seconds is a mis-tap, not a listen.
        guard ended.timeIntervalSince(now.sideStarted) > 30 else { return }
        plays = PlayLog.adding(releaseId: now.releaseId, side: now.side.isEmpty ? "A" : now.side,
                               started: max(now.sideStarted, ended.addingTimeInterval(-TimeInterval(PlayLog.longestSide))),
                               ended: ended, heard: now.heard, to: plays)
    }

    /// The side after the one that's on, if there is one.
    var nextSide: Side? {
        guard let now = nowPlaying else { return nil }
        let all = sides(of: now.releaseId)
        guard let i = all.firstIndex(where: { $0.name == now.side }), i + 1 < all.count else { return nil }
        return all[i + 1]
    }

    /// The side should have finished a while ago and nobody said so.
    func isOverdue(at date: Date = .now) -> Bool {
        guard let now = nowPlaying else { return false }
        let elapsed = date.timeIntervalSince(now.sideStarted)
        if let length = currentSide?.seconds { return elapsed > Double(length) + 180 }
        return elapsed > 45 * 60
    }

    /// She came back after the side ended. If there's no side left, it's finished: log it and stop.
    func settleOverdue() {
        if isOverdue(), nextSide == nil { stop() }
    }

    /// "Yes, the next side got a spin": it started when the last one ended.
    func playedNextSide() {
        guard let current = nowPlaying, let next = nextSide else { stop(); return }
        let ended = current.sideStarted.addingTimeInterval(TimeInterval(currentSide?.seconds ?? 20 * 60))
        finishSide()
        nowPlaying = NowPlaying(releaseId: current.releaseId, side: next.name, sideStarted: ended, heard: current.heard)
        save()
        if isOverdue() { settleOverdue() } else { scheduleFlipReminder() }
    }

    /// The record that just finished or is on: what a pick should follow.
    func recentRelease() -> Int? {
        if let now = nowPlaying { return now.releaseId }
        guard let last = plays.last, Date().timeIntervalSince(last.ended) < 3600 else { return nil }
        return last.releaseId
    }

    // MARK: Stylus

    func cleanedStylus() { stylusCleaned = Date(); save() }

    // MARK: Flip reminder

    /// A notification when the side should be over, so she knows to turn it over from the couch.
    private func scheduleFlipReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["flip"])
        guard let now = nowPlaying, let length = currentSide?.seconds else { return }
        let fire = now.sideStarted.addingTimeInterval(TimeInterval(length)).timeIntervalSinceNow
        guard fire > 5 else { return }
        let sideLabel = currentSide?.label ?? "The side"
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = "Time to flip"
            content.body = "\(sideLabel.isEmpty ? "The record" : sideLabel) has finished."
            content.sound = .default
            content.categoryIdentifier = FlipNotifications.category
            try? await center.add(UNNotificationRequest(identifier: "flip", content: content,
                                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: fire, repeats: false)))
        }
    }
}

/// The Flipped and Done buttons on the "Time to flip" notification: tap one from the Lock Screen
/// and the side is logged without opening Crate.
final class FlipNotifications: NSObject, UNUserNotificationCenterDelegate {
    static let shared = FlipNotifications()
    static let category = "flip"

    func register() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let flipped = UNNotificationAction(identifier: "flipped", title: "Flipped it")
        let done = UNNotificationAction(identifier: "done", title: "Done for now")
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [flipped, done],
                                                                 intentIdentifiers: [])])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        await MainActor.run {
            switch action {
            case "flipped": PlayLogStore.shared.flip()
            case "done": PlayLogStore.shared.stop()
            default: break
            }
        }
    }

    /// Show it even when Crate is open.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }
}
