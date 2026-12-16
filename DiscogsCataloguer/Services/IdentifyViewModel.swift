import Foundation
import Observation
import CatalogCore

/// UI state for one item; wraps CatalogCore.Identifier.
@MainActor
@Observable
final class IdentifyViewModel: Identifiable, Hashable {
    enum Stage {
        case working(String)
        case needDetails
        case candidates(ranked: [Candidate], confident: Bool, question: Question?)
        case added(ReleaseSummary, folder: String)
        case failed(String)
    }

    private(set) var stage: Stage = .working("Reading barcodes and text…")
    private(set) var aiCost: Double = 0
    private(set) var usedAI = false
    /// Which helpers were asked, for the footer ("Apple Intelligence, Gemini").
    private(set) var helpedBy: [String] = []
    /// Why the helpers couldn't help (e.g. Gemini's free limit), if none could.
    private(set) var helperError: String?
    /// Release chosen for adding, with full details loaded.
    var selected: ReleaseSummary?
    private(set) var ownedCopies = 0
    /// What the phone read on the cover, to pre-fill the "type what's printed" form.
    private(set) var coverGuess = (artist: "", title: "", catno: "")
    /// Set when a typed search found nothing, to say so above the form.
    private(set) var noMatchFor: String?

    /// Set when choosing a release for someone else (a haul row) instead of adding it here.
    @ObservationIgnored var onPick: ((Candidate) -> Void)?
    var isPicking: Bool { onPick != nil }

    let settings: AppSettings
    let discogs: DiscogsClient
    @ObservationIgnored private let identifier: Identifier
    @ObservationIgnored private var task: Task<Void, Never>?

    nonisolated static func == (a: IdentifyViewModel, b: IdentifyViewModel) -> Bool { a === b }
    nonisolated func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    init(settings: AppSettings) {
        self.settings = settings
        self.discogs = settings.discogs()
        self.identifier = Identifier(discogs: discogs, readers: settings.photoReaders())
        let identifier = self.identifier
        Task { [weak self] in
            await identifier.onProgress { message in
                Task { @MainActor in
                    guard let self, case .working = self.stage else { return }
                    self.stage = .working(message)
                }
            }
        }
    }

    var isWorking: Bool { if case .working = stage { return true }; return false }

    // MARK: Actions

    func start(photos: [CapturedPhoto], format: MediaFormat) {
        run("Reading barcodes and text…") {
            let evidence = await ImageTools.onDeviceEvidence(photos, format: format)
            let guess = CoverText.formGuess(evidence.ocrText)
            await MainActor.run { self.coverGuess = guess }
            let inputs = await ImageTools.photoInputs(photos)
            return try await self.identifier.start(onDevice: evidence, photos: inputs)
        }
    }

    func submitDetails(artist: String, title: String, catno: String) {
        coverGuess = (artist, title, catno)
        noMatchFor = [artist, title, catno].filter { !$0.isEmpty }.joined(separator: " · ")
        run("Searching Discogs…") {
            try await self.identifier.addDetails(ItemFacts(artist: artist, title: title,
                                                           catalogNumbers: catno.isEmpty ? [] : [catno]))
        }
    }

    func answer(_ attribute: Attribute, _ value: String?) {
        run("Narrowing down…") { try await self.identifier.answer(attribute, value: value) }
    }

    func answerRunout(_ text: String, photos: [CapturedPhoto]) {
        run("Comparing runouts…") {
            let ocr = await ImageTools.onDeviceText(photos)
            return try await self.identifier.answerRunout(text, ocr: ocr)
        }
    }

    /// Load full details of a candidate for review / adding (free Discogs call).
    func select(_ candidate: Candidate) async {
        if let onPick { onPick(candidate); return }
        do {
            selected = try await discogs.releaseSummary(candidate.id)
            ownedCopies = (try? await discogs.ownedCopies(username: settings.username, releaseId: candidate.id)) ?? 0
        } catch {
            stage = .failed(error.localizedDescription)
        }
    }

    func markAdded(_ summary: ReleaseSummary, folder: String) {
        selected = nil
        stage = .added(summary, folder: folder)
    }

    func cancel() { task?.cancel() }

    // MARK: Internals

    private func run(_ message: String, _ body: @escaping () async throws -> IdentifyStep) {
        stage = .working(message)
        task = Task {
            do {
                let step = try await body()
                aiCost = await identifier.aiCost
                usedAI = await identifier.usedAI
                helpedBy = await identifier.helpedBy
                helperError = await identifier.readerError
                switch step {
                case .needDetails: stage = .needDetails
                case let .candidates(ranked, confident, question):
                    stage = .candidates(ranked: ranked, confident: confident, question: question)
                }
            } catch is CancellationError {
                stage = .failed("Cancelled.")
            } catch {
                stage = .failed(error.localizedDescription)
            }
        }
    }
}
