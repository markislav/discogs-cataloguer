import Foundation
import Observation
import CatalogCore

/// UI state for one identification session; wraps CatalogCore.IdentificationEngine.
@MainActor
@Observable
final class IdentifyViewModel: Identifiable, Hashable {
    enum Stage {
        case working
        case question(FollowUpQuestion)
        case result(Identification, ReleaseSummary)
        case added(ReleaseSummary, folder: String)
        case failed(String)
    }

    struct LogLine: Identifiable {
        enum Kind { case note, lookup, warning, user }
        let id = UUID()
        let kind: Kind
        let text: String
    }

    private(set) var stage: Stage = .working
    private(set) var log: [LogLine] = []
    private(set) var ownedCopies = 0
    /// Lazily loaded details of the alternatives Claude listed.
    private(set) var alternativeSummaries: [Int: ReleaseSummary] = [:]

    let settings: AppSettings
    let discogs: DiscogsClient
    @ObservationIgnored private let engine: IdentificationEngine
    @ObservationIgnored private var task: Task<Void, Never>?

    nonisolated static func == (a: IdentifyViewModel, b: IdentifyViewModel) -> Bool { a === b }
    nonisolated func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    init(settings: AppSettings) {
        self.settings = settings
        self.discogs = settings.discogs()
        self.engine = IdentificationEngine(claude: settings.claude(), discogs: discogs)
    }

    var isWorking: Bool { if case .working = stage { return true }; return false }

    // MARK: Actions

    func start(photos: [CapturedPhoto], format: MediaFormat, notes: String) async {
        await engine.setEventHandler { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        run {
            let inputs = await ImageTools.photoInputs(photos)
            let codes = Set(inputs.flatMap(\.barcodes))
            if !codes.isEmpty {
                await MainActor.run { self.append(.lookup, "Read barcode on-device: \(codes.sorted().joined(separator: ", "))") }
            }
            return try await self.engine.start(photos: inputs, format: format, userNotes: notes)
        }
    }

    func answer(_ text: String, photos: [CapturedPhoto]) {
        append(.user, text.isEmpty ? "Sent \(photos.count) photo(s)" : text)
        run {
            let inputs = await ImageTools.photoInputs(photos)
            return try await self.engine.answer(text, photos: inputs)
        }
    }

    func reject(_ feedback: String, photos: [CapturedPhoto]) {
        append(.user, "Not this one. \(feedback)")
        run {
            let inputs = await ImageTools.photoInputs(photos)
            return try await self.engine.reject(feedback: feedback, photos: inputs)
        }
    }

    /// The owner picked one of Claude's listed alternatives instead.
    func choose(alternative id: Int) {
        guard case .result(let ident, _) = stage, let summary = alternativeSummaries[id] else { return }
        let chosen = Identification(releaseId: id, confidence: .medium,
                                    summary: "Chosen by you from the alternatives.",
                                    matchedEvidence: [], unresolved: [],
                                    alternatives: ident.alternatives.filter { $0.releaseId != id }
                                        + [.init(releaseId: ident.releaseId, reason: "Claude's original pick")])
        stage = .result(chosen, summary)
        Task { await refreshOwnership(id) }
    }

    func markAdded(_ summary: ReleaseSummary, folder: String) {
        stage = .added(summary, folder: folder)
    }

    func cancel() { task?.cancel() }

    // MARK: Internals

    private func run(_ body: @escaping () async throws -> EngineOutcome) {
        stage = .working
        task = Task {
            do {
                let outcome = try await body()
                await present(outcome)
            } catch is CancellationError {
                stage = .failed("Cancelled.")
            } catch {
                stage = .failed(error.localizedDescription)
            }
        }
    }

    private func present(_ outcome: EngineOutcome) async {
        switch outcome {
        case .question(let q):
            stage = .question(q)
        case .identified(let ident):
            do {
                let summary = try await discogs.releaseSummary(ident.releaseId)
                stage = .result(ident, summary)
                await refreshOwnership(ident.releaseId)
                for alt in ident.alternatives {
                    if let s = try? await discogs.releaseSummary(alt.releaseId) { alternativeSummaries[alt.releaseId] = s }
                }
            } catch {
                stage = .failed("Claude chose release \(ident.releaseId) but it couldn't be loaded: \(error.localizedDescription)")
            }
        }
    }

    private func refreshOwnership(_ releaseId: Int) async {
        ownedCopies = (try? await discogs.ownedCopies(username: settings.username, releaseId: releaseId)) ?? 0
    }

    private func handle(_ event: EngineEvent) {
        switch event {
        case .thinking: break
        case .note(let t): append(.note, t)
        case .tool(let t): append(.lookup, t)
        case .toolFailed(let t): append(.warning, t)
        }
    }

    private func append(_ kind: LogLine.Kind, _ text: String) {
        log.append(LogLine(kind: kind, text: text))
    }
}
