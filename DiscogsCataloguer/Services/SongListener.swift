import Foundation
import Observation
import ShazamKit
import CatalogCore

/// Listens to the turntable through the microphone and finds the record on her shelf. Apple's
/// ShazamKit names the song (free; the audio is turned into a fingerprint on the phone, no recording
/// is kept); HeardMatch turns that into one of her records, then the side and how far in.
@MainActor
@Observable
final class SongListener {
    enum State: Equatable {
        case idle, listening, finding
        /// Several of her records have this song: which one is on?
        case choose(song: String, options: [Int])
        case failed(String)
    }
    private(set) var state: State = .idle
    @ObservationIgnored private var session: SHManagedSession?

    /// Listen, find the record, and start it playing. Returns true when something started.
    func identify(library: LibraryStore, playLog: PlayLogStore, settings: AppSettings) async -> Bool {
        state = .listening
        let session = SHManagedSession()
        self.session = session
        defer { self.session = nil }

        let song: (title: String, artist: String, offset: TimeInterval)
        switch await session.result() {
        case .match(let match):
            guard let item = match.mediaItems.first, let title = item.title, let artist = item.artist else {
                state = .failed("Heard something, but couldn't name it. Try again in the middle of a song.")
                return false
            }
            song = (title, artist, item.predictedCurrentMatchOffset)
        case .noMatch:
            state = .failed("Couldn't make out the song. Try again with the volume up a little, away from talking.")
            return false
        case .error(let error, _):
            state = .failed(Self.explain(error))
            return false
        @unknown default:
            state = .failed("Couldn't listen just now. Try again.")
            return false
        }

        state = .finding
        let candidates = HeardMatch.candidates(artist: song.artist, in: library.library.items)
        guard !candidates.isEmpty else {
            state = .failed("That's \"\(song.title)\" by \(song.artist), but it isn't in your collection.")
            return false
        }
        // Her copies' tracklists say which record has the song, which side, and how far in.
        for c in candidates.prefix(8) { await playLog.loadTracks(c.releaseId, settings: settings) }
        let lists = Dictionary(uniqueKeysWithValues: candidates.prefix(8).compactMap { c in
            playLog.tracklists[c.releaseId].map { (c.releaseId, $0) }
        })
        if let found = HeardMatch.locate(song: song.title, in: lists) {
            // The same song on two of her records (an album and a best-of): ask rather than guess.
            let others = lists.filter { id, tracks in id != found.releaseId
                && HeardMatch.locate(song: song.title, in: [id: tracks]) != nil }.map(\.key)
            if !others.isEmpty {
                state = .choose(song: song.title, options: [found.releaseId] + others)
                return false
            }
            await start(found.releaseId, track: found.track, offset: song.offset, playLog: playLog, settings: settings)
            return true
        }
        if candidates.count == 1 {
            await playLog.start(candidates[0].releaseId, heard: true, settings: settings)
            state = .idle
            return true
        }
        state = .choose(song: song.title, options: candidates.prefix(8).map(\.releaseId))
        return false
    }

    /// She picked which record it is.
    func chose(_ releaseId: Int, song: String, playLog: PlayLogStore, settings: AppSettings) async {
        let track = (playLog.tracklists[releaseId] ?? []).first {
            HeardMatch.locate(song: song, in: [releaseId: [$0]]) != nil
        }
        if let track {
            await start(releaseId, track: track, offset: 0, playLog: playLog, settings: settings)
        } else {
            await playLog.start(releaseId, heard: true, settings: settings)
        }
        state = .idle
    }

    private func start(_ releaseId: Int, track: Track, offset: TimeInterval, playLog: PlayLogStore, settings: AppSettings) async {
        let side = Tracklist.sides(playLog.tracklists[releaseId] ?? []).first { $0.name == track.side }
        let index = side?.tracks.firstIndex(of: track) ?? 0
        let into = TimeInterval(side?.start(of: index) ?? 0) + max(0, offset)
        await playLog.start(releaseId, side: track.side, into: into, heard: true, settings: settings)
        state = .idle
    }

    func cancel() {
        session?.cancel()
        state = .idle
    }

    func reset() { state = .idle }

    /// Set once Apple has refused song matching for this app (free signing can't switch it on).
    static var unavailable: Bool {
        get { UserDefaults.standard.bool(forKey: "listenUnavailable") }
        set { UserDefaults.standard.set(newValue, forKey: "listenUnavailable") }
    }

    static func explain(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == "com.apple.ShazamKit" || ns.domain.contains("Shazam") {
            // 202: the match attempt was refused, which is what free signing gets.
            if ns.code == 202 { unavailable = true }
            return "Listening isn't available on this copy of Crate yet. Search your shelf instead."
        }
        if ns.domain == NSOSStatusErrorDomain || ns.localizedDescription.lowercased().contains("microphone") {
            return "Crate can't use the microphone. Turn it on in Settings → Crate → Microphone."
        }
        return "Couldn't listen just now: \(ns.localizedDescription)"
    }
}
