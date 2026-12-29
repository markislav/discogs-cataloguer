import SwiftUI
import VisionKit
import CatalogCore

/// In-store: "do we already have these, and is anything here worth a look?"
struct CheckView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var store
    @Environment(CheckHistory.self) private var history
    @Environment(Connectivity.self) private var connectivity
    @State private var confirmClear = false
    @AppStorage("welcomeDismissed") private var welcomeDismissed = false
    @State private var showCamera = false
    @State private var showScanner = false
    @State private var showTips = false
    @State private var libraryRequest: String?
    @State private var shelf: ShelfSession?
    @State private var query = ""
    @State private var openRelease: ReleaseRef?
    /// A photo from another app, opened as a new check as soon as it arrives.
    @Binding var handedOver: CapturedPhoto?

    var body: some View {
        NavigationStack {
            ScrollView {
                let covers = store.library.recentCovers()
                if !covers.isEmpty {
                    Text("New in the crate").jCard()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal).padding(.top, 8)
                    CoverBanner(items: covers)
                }
                statusButton
                    .padding(.horizontal)
                    .padding(.top, covers.isEmpty ? 8 : 4)

                Text("Do I have it?")
                    .font(.largeTitle.bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 8)

                VStack(spacing: 16) {
                    SearchField(text: $query, prompt: "Search your collection…")

                    if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                        SearchResults(query: query, onOpen: { openRelease = $0 })
                    } else {
                        if !welcomeDismissed { welcomeCard }

                        Button { showCamera = true } label: {
                            VStack(spacing: 10) {
                                Image(systemName: "camera.viewfinder").font(.system(size: 54))
                                Text("Check a photo").font(.title2.bold())
                                Text("Shelves, crates, stacks or a single cover. See what you have, what you want and what you'd love.")
                                    .font(.subheadline).multilineTextAlignment(.center).opacity(0.85)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28).padding(.horizontal)
                            .background(.tint, in: RoundedRectangle(cornerRadius: 22))
                            .shadow(color: Theme.accent.opacity(0.45), radius: 16, y: 4)   // a little neon
                        }

                        HStack(spacing: 12) {
                            SmallAction(icon: "barcode.viewfinder", title: "Scan barcodes") { showScanner = true }
                            SmallAction(icon: "photo.on.rectangle", title: "Photos & screenshots") { libraryRequest = "Shelf" }
                        }

                        Button { showTips = true } label: { Label("Tips for good photos", systemImage: "questionmark.circle") }
                            .font(.footnote)

                        if !history.sessions.isEmpty { recentChecks }
                    }
                }
                .padding()
                .disabled(store.isEmpty)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background.ignoresSafeArea())
            .refreshable { await store.sync(settings) }
            .navigationTitle("Do I have it?")
            .toolbar(.hidden, for: .navigationBar)   // banner sits above our own title
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in open(ShelfSession(first: CapturedPhoto(label: "Shelf", image: image))) }
                    .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showScanner) {
                BarcodeCheckView(index: store.index, discogs: settings.discogs())
            }
            .photoSourcePicker(request: $libraryRequest, onCaptureMany: { open(ShelfSession(photos: $0)) })
            .navigationDestination(item: $shelf) { session in
                ShelfCheckView(session: session)
            }
            .sheet(item: $openRelease) { ref in ReleaseSheet(ref: ref) }
            .onChange(of: handedOver?.id, initial: true) { openHandedOver() }
            // A photo that arrived before the collection had downloaded opens once it has.
            .onChange(of: store.isEmpty) { openHandedOver() }
            .alert("Tips for good photos", isPresented: $showTips) {
                Button("Got it", role: .cancel) {}
            } message: {
                Text("Stand about an arm's length away and photograph half a shelf at a time. Avoid glare from shop lights, and hold the phone square to the shelf. For a single CD, a photo of the cover or the barcode works too. Checking a listing? Screenshot it and zoom in so each cover is clear. Several screenshots can go in one check.")
            }
        }
    }

    /// Opens a photo from another app as a new check, once there's a collection to check it against.
    private func openHandedOver() {
        guard let photo = handedOver, !store.isEmpty else { return }
        handedOver = nil
        showCamera = false
        showScanner = false
        openRelease = nil
        open(ShelfSession(first: photo))
    }

    private func open(_ session: ShelfSession) {
        history.add(session)
        shelf = session
    }

    private func reopen(_ session: ShelfSession) {
        session.markSeen()
        shelf = session
    }

    /// Collection status; tap (or pull down) to refresh.
    @ViewBuilder private var statusButton: some View {
        VStack(alignment: .leading, spacing: 4) {
            if store.isEmpty {
                Button { Task { await store.sync(settings) } } label: {
                    Label(store.syncing ? store.progress : "Download my collection", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.syncing || !settings.isConfigured)
                if !settings.isConfigured {
                    Text("Connect your Discogs account in Settings first.").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Button { Task { await store.sync(settings) } } label: {
                    HStack(spacing: 6) {
                        Text(store.syncing ? store.progress : store.statusLine)
                        if store.syncing { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise") }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .disabled(store.syncing)
                .accessibilityHint("Refreshes your collection from Discogs")
            }
            if !connectivity.isOnline {
                Label(history.waitingCount > 0
                      ? "No signal · \(history.waitingCount) check\(history.waitingCount == 1 ? "" : "s") will finish when you're back online"
                      : "No signal · checks use the copy of your collection on this phone",
                      systemImage: "wifi.slash")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.wanted)
            } else if let error = store.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var welcomeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Welcome to Christine's Crate").font(.title3.bold())
            Label("**Check a photo** of a shelf, a crate or an online listing to see what you have, what's on your wantlist, and picks for you. Shop photos work without signal.",
                  systemImage: "camera.viewfinder")
            Label("**Scan barcodes** for a quick yes or no, one item at a time.", systemImage: "barcode.viewfinder")
            Label("**Add** a single record or a whole haul to your Discogs at home.", systemImage: "plus.square.on.square")
            Button("Got it") { withAnimation { welcomeDismissed = true } }
                .buttonStyle(.bordered)
        }
        .font(.subheadline)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private var recentChecks: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent checks").font(.headline)
                Spacer()
                Button("Clear all") { confirmClear = true }
                    .font(.subheadline)
                    .confirmationDialog("Clear all recent checks?", isPresented: $confirmClear, titleVisibility: .visible) {
                        Button("Clear all", role: .destructive) { withAnimation { history.clear() } }
                    } message: {
                        Text("Their photos and results are removed from the phone.")
                    }
            }
            ForEach(history.sessions) { session in
                Button { reopen(session) } label: {
                    HStack(spacing: 12) {
                        Image(uiImage: session.firstPhoto.image).resizable().scaledToFill()
                            .frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.summaryLine).font(.subheadline).lineLimit(2)
                            if session.waitingForSignal {
                                Label("Waiting for signal", systemImage: "wifi.slash")
                                    .font(.caption.weight(.medium)).foregroundStyle(Theme.wanted)
                            } else if session.finishedWhileAway {
                                Label("Finished checking", systemImage: "sparkles")
                                    .font(.caption.weight(.medium)).foregroundStyle(Theme.accent)
                            } else {
                                Text(session.createdAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
                                     + (session.allPhotos.count > 1 ? " · \(session.allPhotos.count) photos" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { withAnimation { history.remove(session) } }
                }
            }
            Text("Touch and hold a check to delete it.").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SmallAction: View {
    let icon: String, title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.footnote.bold())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Shelf session

/// One shelf check: one or more photos, everything read from them, and the findings.
@MainActor
@Observable
final class ShelfSession: Identifiable, Hashable {
    enum Phase: Equatable { case reading(Double), lookingUp(done: Int, of: Int), done }

    private(set) var photos: [CapturedPhoto] = []
    private(set) var phase: Phase = .reading(0)
    private(set) var spines: [SpineResult] = []
    private(set) var findings: [ShelfFinding] = []
    private(set) var claudeState: ClaudeState = .idle
    /// Set when the first photo turns out to be one item (a single cover) rather than a shelf.
    private(set) var verdict: ItemVerdict?
    /// Show the one-item answer instead of shelf results.
    var showsSingleItem: Bool { verdict != nil && photos.count == 1 }
    var isReading: Bool { if case .reading = phase { true } else { false } }
    /// The title wasn't printed: Gemini named the album from its cover art.
    func fromArt(_ spineId: Int) -> Bool { spines.first { $0.id == spineId }?.seen?.titleFromArt == true }
    @ObservationIgnored private var lines: [[TextLine]] = []
    /// The phone's own reading of each photo, so its finds can say which photo they're in.
    @ObservationIgnored private var linesByPhoto: [UUID: [[TextLine]]] = [:]
    @ObservationIgnored private var ocrPhoto: [String: Int] = [:]
    @ObservationIgnored private var adviceTask: Task<Void, Never>?
    /// The first photo's cover read, kept so a single-item check can finish once back online.
    @ObservationIgnored private var coverRead: ImageTools.CoverRead?
    /// Photos saved from an earlier run of the app, read when the check is next opened.
    @ObservationIgnored private var queued: [CapturedPhoto] = []
    @ObservationIgnored private var savedSummary: String?
    /// Called whenever something worth saving changes.
    @ObservationIgnored var onSave: ((ShelfSession) -> Void)?
    /// What Gemini listed in each photo (by photo id); missing when it hasn't read that photo.
    @ObservationIgnored private var seenByPhoto: [UUID: [SeenItem]] = [:]
    /// "Gemini read this shelf", or why it couldn't.
    private(set) var readNote: String?

    /// Checked with no signal: matched against the collection on the phone, Discogs lookups still to do.
    private(set) var waitingForSignal = false
    /// Finished after coming back online and not opened since.
    private(set) var finishedWhileAway = false

    enum ClaudeState: Equatable { case idle, working, done(picks: Int, cost: Double), failed(String) }

    nonisolated static func == (a: ShelfSession, b: ShelfSession) -> Bool { a === b }
    nonisolated func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    let id: UUID
    let firstPhoto: CapturedPhoto
    let createdAt: Date
    @ObservationIgnored private(set) var begun = false

    init(first: CapturedPhoto) {
        id = UUID(); firstPhoto = first; createdAt = .now; queued = [first]
    }

    /// Several photos of the same shelf, picked together.
    init(photos: [CapturedPhoto]) {
        id = UUID(); firstPhoto = photos[0]; createdAt = .now; queued = photos
        pickedTogether = photos.count > 1
    }
    /// Several photos chosen at once: a shelf, never a single item.
    @ObservationIgnored private var pickedTogether = false

    /// What a finished check found, saved with it so reopening shows the same results without
    /// reading the photos (or asking Gemini) again.
    struct Saved: Codable, Sendable {
        var spines: [SpineResult]
        var findings: [ShelfFinding]
        var readNote: String?
        /// What Gemini listed in each photo, in photo order (nil = it didn't read that one).
        var seen: [[SeenItem]?]
    }

    /// Done, with signal, and not a single spine or item read.
    var readNothing: Bool { begun && phase == .done && !waitingForSignal && spines.isEmpty && verdict == nil && claudeState == .idle }

    var saved: Saved? {
        guard begun, phase == .done, !waitingForSignal, !showsSingleItem, !spines.isEmpty else { return nil }
        return Saved(spines: spines, findings: findings, readNote: readNote, seen: photos.map { seenByPhoto[$0.id] })
    }

    /// A check saved by an earlier run of the app.
    init(restoring id: UUID, createdAt: Date, photos: [CapturedPhoto], summary: String, waiting: Bool, finishedWhileAway: Bool,
         results: Saved? = nil) {
        self.id = id; self.createdAt = createdAt; firstPhoto = photos[0]; queued = photos
        savedSummary = summary; waitingForSignal = waiting; self.finishedWhileAway = finishedWhileAway
        if let results, !waiting {
            self.photos = photos; queued = []; begun = true
            spines = results.spines; findings = results.findings; readNote = results.readNote
            for (photo, seen) in zip(photos, results.seen) { if let seen { seenByPhoto[photo.id] = seen } }
            phase = .done
        }
    }

    /// Every photo, including ones not read yet.
    var allPhotos: [CapturedPhoto] { photos + queued }

    /// Reads the photos, once (reopening a recent check doesn't read them again).
    func begin(store: LibraryStore, settings: AppSettings, online: Bool) async {
        guard !begun else { await readTask?.value; return }
        begun = true
        let toRead = queued
        queued = []
        // Its own task, so leaving the screen mid-read doesn't cut Gemini off.
        readTask = Task {
            for photo in toRead { await read(photo, store: store, settings: settings, online: online) }
            finish(store: store, settings: settings, online: online)
        }
        await readTask?.value
    }
    @ObservationIgnored private var readTask: Task<Void, Never>?

    /// Start again from the photos: a fresh read (Gemini included) and fresh lookups.
    func readAgain(store: LibraryStore, settings: AppSettings, online: Bool) async {
        guard phase == .done else { return }
        adviceTask?.cancel()
        queued = photos; photos = []
        spines = []; findings = []; lines = []; seenByPhoto = [:]
        verdict = nil; coverRead = nil; readNote = nil; claudeState = .idle
        phase = .reading(0)
        begun = false
        await begin(store: store, settings: settings, online: online)
    }

    func add(_ photo: CapturedPhoto, store: LibraryStore, settings: AppSettings, online: Bool) async {
        await read(photo, store: store, settings: settings, online: online)
        finish(store: store, settings: settings, online: online)
    }

    /// Back online: do the Discogs lookups that were skipped.
    func resume(store: LibraryStore, settings: AppSettings) async {
        guard waitingForSignal else { return }
        if !begun {
            // Saved before the app closed: read the photos again, this time with signal.
            waitingForSignal = false
            await begin(store: store, settings: settings, online: true)
        } else {
            waitingForSignal = false
            await geminiCatchUp(store: store, settings: settings)
            if verdict?.source != .library { await checkSingleItem(store: store, settings: settings, online: true) }
            finish(store: store, settings: settings, online: true)
        }
        await adviceTask?.value
        finishedWhileAway = true
        onSave?(self)
    }

    /// The check has been looked at.
    func markSeen() {
        guard finishedWhileAway else { return }
        finishedWhileAway = false
        onSave?(self)
    }

    var summaryLine: String {
        if !begun, let savedSummary {
            // Checks saved before the wording changed: "Read 26 spines · 5 you have · 6 picks for you".
            return savedSummary
                .replacingOccurrences(of: #"^Read (\d+) spines? · "#, with: "$1 found · ", options: .regularExpression)
                .replacingOccurrences(of: #" for you$"#, with: "", options: .regularExpression)
        }
        if showsSingleItem, let v = verdict { return DisplayName.clean(v.title) }
        return "\(shownCount) found · \(alreadyHaveAlbums.count) you have · \(worthALook.count) pick\(worthALook.count == 1 ? "" : "s")"
    }

    /// Rows on the results screen. Reads that were dropped as stray text (tracklists, scraps)
    /// aren't counted: "10 found" over three rows looked broken.
    /// She chose the right record for a row ("Not this one?"): swap it in and work out again
    /// whether she has it and whether it's a pick.
    func correct(_ id: Int, to release: Candidate, store: LibraryStore) {
        guard let i = findings.firstIndex(where: { $0.id == id }) else { return }
        findings[i] = Recommender.corrected(findings[i], to: release, index: store.index, profile: store.profile)
        onSave?(self)
    }

    /// What to search for when a row is wrong: the artist that was read, else the whole read.
    /// The format Gemini saw for this item, as Discogs names it.
    func seenFormat(_ id: Int) -> String? { spines.first { $0.id == id }?.seen?.discogsFormat }

    func correctionQuery(_ id: Int) -> String {
        let seen = spines.first { $0.id == id }?.seen
        if let artist = seen?.artist, !artist.isEmpty { return artist }
        return SpineFix.clean(findings.first { $0.id == id }?.spineText ?? "")
    }

    /// Just this item, cut from its photo, so she can see what she's naming.
    func crop(ofSpine id: Int) -> UIImage? {
        guard let seen = spines.first(where: { $0.id == id })?.seen, let box = seen.box,
              let photo = photos.first(where: { seenByPhoto[$0.id]?.contains(seen) == true }),
              let cg = ImageTools.normalized(photo.image, maxDimension: 2400).cgImage else { return nil }
        let w = Double(cg.width), h = Double(cg.height)
        // Boxes are Vision's: 0–1, origin bottom left.
        let rect = CGRect(x: box.x * w, y: (1 - box.y - box.height) * h, width: box.width * w, height: box.height * h)
            .insetBy(dx: -box.width * w * 0.04, dy: -box.height * h * 0.04).integral
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return cg.cropping(to: rect).map { UIImage(cgImage: $0) }
    }

    /// Most of what was read couldn't be named: worth suggesting Read again.
    var readPoorly: Bool {
        phase == .done && !waitingForSignal && !showsSingleItem
            && others.count >= 2 && others.count * 2 >= shownCount
    }

    var shownCount: Int {
        wanted.count + worthALook.count + artistHints.count + alreadyHaveAlbums.count + others.count
    }

    // Derived lists for the UI.
    var wanted: [(SpineResult?, ShelfFinding?, [DiscogsItem])] {
        let fromSpines = spines.filter { $0.owned.isEmpty && !$0.wanted.isEmpty }.map { ($0 as SpineResult?, nil as ShelfFinding?, $0.wanted) }
        let fromLookups = findings.compactMap { f -> (SpineResult?, ShelfFinding?, [DiscogsItem])? in
            if case .wanted(let items) = f.ownership { return (nil, f, items) }
            return nil
        }
        return fromSpines + fromLookups
    }
    var worthALook: [ShelfFinding] {
        findings.filter { $0.ownership == .notOwned && $0.isWorthALook }
            // Specific reasons first; picks only in her usual genres go last, as maybes.
            .sorted { ($0.isMaybe ? 0 : 1, $0.claudeReason != nil ? 1 : 0, $0.score) > ($1.isMaybe ? 0 : 1, $1.claudeReason != nil ? 1 : 0, $1.score) }
    }
    var alreadyHave: [(text: String, items: [DiscogsItem], otherPressing: Bool, spine: Int)] {
        spines.filter { !$0.owned.isEmpty }.map { ($0.text, $0.owned, false, $0.id) }
            + findings.compactMap { f in
                switch f.ownership {
                case .ownExact(let items): return (f.spineText, items, false, f.id)
                case .ownAlbum(let items): return (f.spineText, items, true, f.id)
                default: return nil
                }
            }
    }
    /// The format most of this shelf is in, from what Gemini saw (nil when mixed or unknown).
    var shelfFormat: String? {
        let formats = photos.flatMap { seenByPhoto[$0.id] ?? [] }.compactMap(\.discogsFormat)
        guard formats.count >= 3 else { return nil }
        let top = Dictionary(grouping: formats) { $0 }.max { $0.value.count < $1.value.count }!
        return Double(top.value.count) / Double(formats.count) >= 0.7 ? top.key : nil
    }

    /// "On Vinyl, not CD" when every copy she owns is in another format than this shelf.
    func otherFormatNote(_ items: [DiscogsItem]) -> String? {
        guard let shelf = shelfFormat else { return nil }
        let owned = Set(items.map { CrateStats.format(of: $0.formats) })
        guard !owned.contains(shelf), let first = owned.sorted().first, first != "Other" else { return nil }
        return "You have it on \(owned.sorted().map(Self.formatWord).joined(separator: " and ")), not \(Self.formatWord(shelf))"
    }

    /// Which photo a read came from (only worth saying when there's more than one), and where
    /// in it Gemini saw the item.
    func location(ofSpine id: Int) -> (photo: Int, box: Box?)? {
        guard let spine = spines.first(where: { $0.id == id }) else { return nil }
        // One photo: only worth pointing at when it holds two copies of the same album.
        // Also when the title came from the cover art, so she can hold the photo against the row.
        guard photos.count > 1 || spine.seen?.titleFromArt == true
                || spines.contains(where: { $0.id != id && $0.seen != nil && $0.text == spine.text }) else { return nil }
        guard let seen = spine.seen else {
            // Read by the phone, not Gemini: the photo is known but not where in it.
            return ocrPhoto[spine.text].map { ($0, nil) }
        }
        guard let i = photos.firstIndex(where: { seenByPhoto[$0.id]?.contains(seen) == true }) else { return nil }
        return (photos.count > 1 ? i : PhotoTag.onlyPhoto, seen.box)
    }

    /// "CD" and "DVD" stay capitals; "vinyl" and "cassette" read as ordinary words.
    static func formatWord(_ f: String) -> String { f.count <= 3 ? f : f.lowercased() }

    /// `alreadyHave` split into one entry per album (artist and title), first sighting first.
    var alreadyHaveAlbums: [(text: String, items: [DiscogsItem], otherPressing: Bool, spine: Int)] {
        var order: [String] = []
        var groups: [String: (text: String, items: [DiscogsItem], otherPressing: Bool, spine: Int)] = [:]
        for h in alreadyHave {
            for item in h.items {
                let key = (item.artist + "|" + item.title).lowercased()
                if groups[key] == nil { order.append(key); groups[key] = (h.text, [], h.otherPressing, h.spine) }
                if !groups[key]!.items.contains(item) { groups[key]!.items.append(item) }
            }
        }
        return order.compactMap { groups[$0] }
    }
    var artistHints: [ShelfFinding] {
        findings.filter { $0.ownership == .notOwned && $0.isArtistHint }
    }
    /// Unidentified reads, minus scraps too short to mean anything ("nkie", "5134712000š").
    var others: [ShelfFinding] {
        findings.filter { f in
            f.ownership == .notOwned && !f.isWorthALook && !f.isArtistHint
                && (f.release != nil || f.spineText.filter(\.isLetter).count >= 6)
        }
    }

    private func read(_ photo: CapturedPhoto, store: LibraryStore, settings: AppSettings, online: Bool) async {
        photos.append(photo)
        phase = .reading(0)
        // Gemini reads the photo (one request lists every item) while the phone does its own reading,
        // which still counts with no signal and fills in anything Gemini missed.
        let gemini = online ? settings.seenItemsReader() : nil
        async let geminiRead: (items: [SeenItem]?, error: String?) = gemini == nil
            ? (nil, nil) : ImageTools.seenItems(photo.image, reader: gemini!, kind: .shelf)
        // The first photo may be a single cover: read it as one item alongside the spine reading.
        let isFirst = photos.count == 1 && !pickedTogether
        async let cover: ImageTools.CoverRead? = isFirst ? ImageTools.coverRead(photo.image) : nil
        let newLines = await ImageTools.spineLines(photo.image) { value in
            Task { @MainActor in self.phase = .reading(value) }
        }
        lines += newLines
        linesByPhoto[photo.id] = newLines
        let seen = await geminiRead
        note(seen, for: photo)
        recomputeSpines(store: store)
        if isFirst, let read = await cover {
            coverRead = read
            await checkSingleItem(store: store, settings: settings, online: online)
        }
        onSave?(self)
    }

    private func note(_ result: (items: [SeenItem]?, error: String?), for photo: CapturedPhoto) {
        if let items = result.items {
            seenByPhoto[photo.id] = items
            readNote = "Gemini read \(photos.count == 1 ? "this photo" : "these photos") · free"
        } else if let error = result.error {
            readNote = error
        }
    }

    private func recomputeSpines(store: LibraryStore) {
        let ocr = store.index.checkSpines(lines)
        ocrPhoto = [:]
        for (i, photo) in photos.enumerated() {
            for r in store.index.checkSpines(linesByPhoto[photo.id] ?? []) where ocrPhoto[r.text] == nil { ocrPhoto[r.text] = i }
        }
        let perPhoto = photos.map { seenByPhoto[$0.id] ?? [] }
        let seen = perPhoto.flatMap { $0 }
        let from = perPhoto.enumerated().flatMap { i, items in items.map { _ in i } }
        spines = seen.isEmpty ? ocr : store.index.checkSeen(seen, photos: from, ocr: ocr)
    }

    /// One item rather than a shelf? Gemini says so by listing just one; without Gemini, a barcode
    /// or big lettering says so.
    private func checkSingleItem(store: LibraryStore, settings: AppSettings, online: Bool) async {
        guard photos.count == 1, let read = coverRead else { return }
        let seen = seenByPhoto[photos[0].id]
        if let seen, seen.count != 1 { verdict = nil; return }
        guard seen != nil || read.looksLikeOneItem else { return }
        // With no signal only the collection on the phone is checked.
        verdict = await ItemCheck.run(barcodes: read.barcodes, coverText: read.text,
                                      index: store.index, discogs: online ? settings.discogs() : nil,
                                      reader: settings.coverReader(), seen: seen?.first)
    }

    /// Back online: Gemini reads the photos it hasn't seen yet.
    private func geminiCatchUp(store: LibraryStore, settings: AppSettings) async {
        guard let gemini = settings.seenItemsReader() else { return }
        for photo in photos where seenByPhoto[photo.id] == nil {
            note(await ImageTools.seenItems(photo.image, reader: gemini, kind: .shelf), for: photo)
        }
        recomputeSpines(store: store)
    }

    private func finish(store: LibraryStore, settings: AppSettings, online: Bool) {
        let settled = showsSingleItem && verdict?.source == .library
        if online { waitingForSignal = false }
        if !online && !settled {
            // Everything that can be done on the phone is done; the rest waits for signal.
            waitingForSignal = true
            phase = .done
        } else if showsSingleItem {
            phase = .done          // no point looking up stray words from one cover
        } else {
            startAdvice(store: store, settings: settings)
        }
        onSave?(self)
    }

    private func startAdvice(store: LibraryStore, settings: AppSettings) {
        adviceTask?.cancel()
        let previousPicks = Dictionary(uniqueKeysWithValues: findings.compactMap { f in f.claudeReason.map { (f.spineText, $0) } })
        let advisor = ShelfAdvisor(discogs: settings.discogs(), index: store.index, profile: store.profile)
        let spines = self.spines
        let named = Set(spines.filter { $0.seen != nil }.map(\.id))
        adviceTask = Task {
            let final = await advisor.advise(spines) { updated in
                Task { @MainActor in
                    var merged = updated
                    for i in merged.indices { merged[i].claudeReason = previousPicks[merged[i].spineText] }
                    self.findings = merged
                    let looked = updated.filter(\.lookedUp).count
                    // Everything Gemini named is looked up; the phone's own scraps are capped at 40.
                    let planned = updated.filter { named.contains($0.id) }.count
                        + min(40, updated.filter { !named.contains($0.id) && $0.spineText.filter(\.isLetter).count >= 6 }.count)
                    self.phase = looked >= planned ? .done : .lookingUp(done: looked, of: planned)
                }
            }
            if !Task.isCancelled {
                phase = .done; _ = final; onSave?(self)
                // Apple Intelligence is free and on the phone, so ask it for picks without waiting to be asked.
                if settings.pickHelper == .apple, claudeState == .idle, findings.contains(where: { $0.release != nil }) {
                    await askForPicks(store: store, settings: settings)
                }
            }
        }
    }

    /// Who made the picks, for the wording.
    private(set) var pickedBy: AppSettings.PickHelper?

    /// Text-only picks from her taste: Claude (~0.1¢) if she has a key, otherwise Apple Intelligence (free).
    func askForPicks(store: LibraryStore, settings: AppSettings) async {
        guard let helper = settings.pickHelper else { return }
        pickedBy = helper
        claudeState = .working
        // Best-guess spines first, so the on-device model's shorter list holds the likeliest ones.
        // The on-device model makes things up about unreadable fragments, so it only sees items
        // identified on Discogs; Claude can cope with raw spine text.
        let candidates = findings.filter { $0.ownership == .notOwned && (helper == .claude || $0.release != nil) }
            .sorted { ($0.release != nil ? 1 : 0, $0.score) > ($1.release != nil ? 1 : 0, $1.score) }
            .map { (id: $0.id, text: $0.release?.title ?? $0.spineText) }
        do {
            let result: ([ClaudeTastePicker.Pick], Double)
            switch helper {
            case .claude:
                let picker = ClaudeTastePicker(client: AnthropicClient(apiKey: settings.anthropicKey))
                result = try await picker.pick(profile: store.profile, spines: candidates)
            case .apple:
                result = (try await AppleIntelligence.picks(profile: store.profile, spines: candidates), 0)
            }
            let (picks, cost) = result
            for p in picks {
                if let i = findings.firstIndex(where: { $0.id == p.spineId }) { findings[i].claudeReason = p.reason }
            }
            claudeState = .done(picks: picks.count, cost: cost)
        } catch {
            claudeState = .failed(error.localizedDescription)
        }
    }
}

// MARK: - Shelf results

struct ShelfCheckView: View {
    let session: ShelfSession
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var store
    @Environment(Connectivity.self) private var connectivity
    @State private var showCamera = false
    @State private var openRelease: ReleaseRef?
    @State private var showHave = false
    @State private var showOthers = false
    @State private var expandedOwned = Set<Int>()
    @State private var fixing: SpineFix?
    @State private var correcting: Correction?
    @State private var viewing: PhotoViewerRequest?
    private var prices: PriceBook { PriceBook.shared }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(Array(session.photos.enumerated()), id: \.element.id) { i, p in
                            Button {
                                viewing = PhotoViewerRequest(images: session.photos.map(\.image), start: i)
                            } label: {
                                Image(uiImage: p.image).resizable().scaledToFill()
                                    .frame(width: 120, height: 90).clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open photo \(i + 1)")
                        }
                        Button { showCamera = true } label: {
                            VStack { Image(systemName: "plus.viewfinder").font(.title2); Text("Add a\nphoto").font(.caption2) }
                                .frame(width: 90, height: 90)
                                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                if session.waitingForSignal {
                    Label {
                        Text("**No signal.** Your collection and wantlist were checked on the phone. Picks and the rest will finish by themselves once you're back online, even if you close the app.")
                    } icon: {
                        Image(systemName: "wifi.slash").foregroundStyle(Theme.wanted)
                    }
                    .font(.footnote)
                } else if !session.showsSingleItem {
                    statusView
                }
                if session.readPoorly {
                    // A garbled first read ("Supertra Supertrae") usually comes back right the second time.
                    Text("Some of this photo didn't read well. Read again often fixes it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                HStack {
                    if let note = session.readNote {
                        Text(note).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if session.phase == .done, !session.waitingForSignal {
                        Button {
                            Task { await session.readAgain(store: store, settings: settings, online: connectivity.isOnline) }
                        } label: {
                            Label("Read again", systemImage: "arrow.clockwise").font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            if session.showsSingleItem, let v = session.verdict {
                Section {
                    VerdictCard(verdict: v) {
                        if let id = v.releaseId { openRelease = ReleaseRef(releaseId: id, alternatives: v.alternatives) }
                    }
                } footer: {
                    Text(v.source == .library
                         ? "Matched your collection on the phone. Tap for details."
                         : "Tap for details.")
                }
            } else if !session.isReading {
                // While the photo is being read there's nothing to show yet: empty "(0)" sections
                // looked like a finished check that found nothing.
                shelfSections
            }
        }
        .navigationTitle("Check")
        .navigationBarTitleDisplayMode(.inline)
        // The home screen hides its bar for the banner; this screen needs one so the list scrolls
        // under a proper top edge rather than behind the floating back button.
        .toolbar(.visible, for: .navigationBar)
        .sheet(item: $correcting) { c in
            NotThisSheet(query: c.query, crop: c.crop, wrongTitle: c.wrongTitle, format: c.format) { release in
                session.correct(c.findingId, to: release, store: store)
                correcting = nil
            }
        }
        .sheet(item: $fixing) { fix in
            SpineFixSheet(fix: fix) { ref in
                fixing = nil
                // Let the fix sheet finish closing before opening the release.
                Task { try? await Task.sleep(for: .milliseconds(450)); openRelease = ref }
            }
        }
        // A celebratory buzz for a wantlist find; a lighter tap for a pick.
        .sensoryFeedback(.success, trigger: session.wanted.count) { old, new in new > old }
        .sensoryFeedback(.impact(weight: .light), trigger: session.worthALook.count) { old, new in new > old }
        .crateBackground()
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                Task {
                    await session.add(CapturedPhoto(label: "Shelf", image: image), store: store, settings: settings,
                                      online: connectivity.isOnline)
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $openRelease) { ref in ReleaseSheet(ref: ref) }
        .fullScreenCover(item: $viewing) { PhotoViewer(request: $0) }
        .task { await session.begin(store: store, settings: settings, online: connectivity.isOnline) }
        .onAppear { session.markSeen() }
        // Prices come last, once the check's own lookups are done: picks first, then the wantlist,
        // then everything else. Nothing she owns needs one.
        .task(id: session.phase == .done && connectivity.isOnline && !session.showsSingleItem) {
            guard session.phase == .done, connectivity.isOnline, !session.showsSingleItem, settings.isConfigured else { return }
            let ids = session.worthALook.compactMap { $0.release?.id }
                + session.wanted.compactMap { $0.1?.release?.id ?? $0.2.first?.releaseId }
                + session.others.compactMap { $0.release?.id }
            await prices.load(ids, client: settings.discogs())
        }
        .onChange(of: session.finishedWhileAway) { _, finished in if finished { session.markSeen() } }
    }

    @ViewBuilder private var shelfSections: some View {
        if !session.wanted.isEmpty {
            Section {
                ForEach(Array(session.wanted.enumerated()), id: \.offset) { _, entry in
                    let (spine, finding, items) = entry
                    let spineId = spine?.id ?? finding?.id
                    FindingRow(title: items.first?.displayTitle ?? finding?.release?.displayTitle ?? finding?.spineText ?? "",
                               thumb: (finding?.release?.thumbURL) ?? items.first?.thumb.flatMap(URL.init(string:)),
                               badge: .wanted, badgeText: "On your wantlist!",
                               lines: [VinylColour.wantNote(seen: spine?.seen?.colour ?? .none, thisColour: finding?.colour,
                                                            wanted: items) ?? CopiesLine.text(items)],
                               price: prices.line(for: finding?.release?.id ?? items.first?.releaseId),
                               read: spine?.text ?? finding?.spineText ?? "",
                               fromArt: spineId.map { session.fromArt($0) } ?? false,
                               photo: spineId.flatMap { session.location(ofSpine: $0) },
                               onPhoto: show,
                               onTap: { openRelease = ReleaseRef(releaseId: finding?.release?.id ?? items[0].releaseId) })
                    .modifier(WantedGlow())
                }
            } header: { Label("On your wantlist", systemImage: "star.fill").foregroundStyle(Theme.wanted) }
        }

        Section {
            if session.worthALook.isEmpty && session.artistHints.isEmpty {
                Text(session.phase == .done ? "Nothing here jumped out this time." : "Looking…")
                    .foregroundStyle(.secondary)
            }
            // The section says these are picks, so rows skip the badge unless it adds something.
            ForEach(session.worthALook) { f in
                if f.isMaybe, f.id == session.worthALook.first(where: \.isMaybe)?.id {
                    Text("Maybe: in genres you collect")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
                FindingRow(title: f.release?.displayTitle ?? f.spineText, thumb: f.release?.thumbURL,
                           badge: f.collectible && f.reasons.count == 1 ? .pick : nil,
                           badgeText: "Collectors want this",
                           detail: f.release?.pressingLine(confirmed: f.pressingConfirmed, colour: f.colour),
                           lines: Array(((f.claudeReason.map { [$0] } ?? []) + f.reasons).prefix(2)),
                           price: prices.line(for: f.release?.id, guessed: f.pressingConfirmed == false ? (f.colour ?? f.release?.year) : nil),
                           read: f.spineText,
                           fromArt: session.fromArt(f.id),
                           photo: session.location(ofSpine: f.id),
                           onPhoto: show,
                           onTap: { if let id = f.release?.id { openRelease = ReleaseRef(releaseId: id) } },
                           onWrong: { correct(f) })
            }
            // Taste matched on the artist, but Discogs couldn't say which album: tap to fix.
            ForEach(session.artistHints) { f in
                FindingRow(title: SpineFix.clean(f.spineText), thumb: nil,
                           badge: .unknown, badgeText: "Artist you collect · album unclear",
                           lines: Array(f.reasons.prefix(1)),
                           photo: session.location(ofSpine: f.id),
                           onPhoto: show,
                           onTap: { fixing = SpineFix(text: f.spineText, format: session.seenFormat(f.id)) })
            }
            claudeButton
        } header: {
            Label("Picks for you", systemImage: "sparkles")
        }

        Section {
            DisclosureGroup("You have these (\(session.alreadyHaveAlbums.count))", isExpanded: $showHave) {
                // One row per album: a read can match more than one (two spines read as one line).
                ForEach(Array(session.alreadyHaveAlbums.enumerated()), id: \.offset) { i, h in
                    OwnedRow(items: h.items, otherPressing: h.otherPressing,
                             formatNote: session.otherFormatNote(h.items),
                             read: h.text,
                             fromArt: session.fromArt(h.spine),
                             photo: session.location(ofSpine: h.spine),
                             expanded: expandedOwned.contains(i),
                             onPhoto: show,
                             onOpen: { openRelease = ReleaseRef(releaseId: $0) }) {
                        if expandedOwned.contains(i) { expandedOwned.remove(i) } else { expandedOwned.insert(i) }
                    }
                }
            }
            DisclosureGroup(session.others.count == 1 ? "Also in the photo (1)" : "Also in the photos (\(session.others.count))",
                            isExpanded: $showOthers) {
                ForEach(session.others) { f in
                    FindingRow(title: f.release?.displayTitle ?? Self.readable(SpineFix.clean(f.spineText)), thumb: f.release?.thumbURL,
                               detail: f.release?.pressingLine(confirmed: f.pressingConfirmed, colour: f.colour),
                               lines: f.release == nil ? [unmatchedNote(f)] : [],
                               price: prices.line(for: f.release?.id, guessed: f.pressingConfirmed == false ? (f.colour ?? f.release?.year) : nil),
                               read: f.release == nil ? "" : f.spineText,
                               fromArt: f.release != nil && session.fromArt(f.id),
                               photo: session.location(ofSpine: f.id),
                               onPhoto: show,
                               onTap: {
                                   if let id = f.release?.id { openRelease = ReleaseRef(releaseId: id) } else { fixing = SpineFix(text: f.spineText, format: session.seenFormat(f.id)) }
                               },
                               onWrong: f.release == nil ? nil : { correct(f) })
                }
            }
        } footer: {
            Text("Missed one? Add a closer photo.")
        }
    }

    private func correct(_ f: ShelfFinding) {
        correcting = Correction(findingId: f.id, query: session.correctionQuery(f.id), crop: session.crop(ofSpine: f.id),
                                wrongTitle: f.release?.displayTitle, format: session.seenFormat(f.id))
    }

    /// Why a row has no Discogs match yet. Gemini usually knows exactly what a record is; it's
    /// only "not sure" when the phone's own scraps were all there was.
    private func unmatchedNote(_ f: ShelfFinding) -> String {
        let named = session.spines.first { $0.id == f.id }?.seen != nil
        if !f.lookedUp && session.phase != .done { return "Looking it up on Discogs…" }
        return named ? "Not found on Discogs. Tap to search." : "Not sure what this is. Tap to name it."
    }

    /// "PAUL ANKA LONELY BOY" → "Paul Anka Lonely Boy", as printed on loud covers.
    static func readable(_ text: String) -> String {
        let letters = text.filter(\.isLetter)
        return !letters.isEmpty && letters == letters.uppercased() ? text.capitalized : text
    }

    /// Opens the photo a row came from, with the item outlined.
    private func show(_ spot: (photo: Int, box: Box?)) {
        viewing = PhotoViewerRequest(images: session.photos.map(\.image), start: max(0, spot.photo), highlight: spot.box)
    }

    @ViewBuilder private var statusView: some View {
        let have = session.alreadyHaveAlbums.count
        let readCount = session.spines.count
        switch session.phase {
        case .reading:
            ReadingStatus(photos: session.photos.count)
        case let .lookingUp(done, total):
            ProgressView(value: Double(done), total: Double(max(total, 1))) {
                Text("\(readCount) read · \(have) you have · looking up the rest (\(done) of \(total))")
                    .font(.subheadline)
            }
        case .done:
            Text(session.summaryLine).font(.subheadline)
        }
    }

    @ViewBuilder private var claudeButton: some View {
        if let helper = settings.pickHelper, !session.findings.isEmpty {
            let who = (session.pickedBy ?? helper) == .claude ? "Claude" : "Apple Intelligence"
            switch session.claudeState {
            case .idle:
                Button { Task { await session.askForPicks(store: store, settings: settings) } } label: {
                    Label(helper == .claude ? "Ask Claude for more picks (≈0.1¢)" : "Look for more picks (free)",
                          systemImage: "wand.and.stars")
                }
                .disabled(session.phase != .done)
            case .working:
                HStack { ProgressView(); Text("\(who) is looking for picks…") }.font(.subheadline)
            case let .done(picks, cost):
                Text(picks == 0 ? "\(who) found nothing else that fits." : "\(who) picked \(picks).")
                    .font(.caption)
                    + Text(cost > 0 ? String(format: "  Cost: $%.4f", cost) : "").font(.caption2).foregroundColor(.secondary)
            case .failed:
                Text("No extra picks from \(who) this time.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// "3 copies · Vinyl, 2× CD" for several, or the one copy's details.
enum CopiesLine {
    static func text(_ items: [DiscogsItem]) -> String {
        guard items.count > 1 else { return items.first?.shortDescription ?? "" }
        var counts: [(String, Int)] = []
        for f in items.map(\.primaryFormat) {
            if let i = counts.firstIndex(where: { $0.0 == f }) { counts[i].1 += 1 } else { counts.append((f, 1)) }
        }
        return "\(items.count) copies · " + counts.map { $0.1 > 1 ? "\($0.1)× \($0.0)" : $0.0 }.joined(separator: ", ")
    }
}

private struct OwnedRow: View {
    let items: [DiscogsItem]
    let otherPressing: Bool
    var formatNote: String? = nil
    var read: String = ""
    var fromArt = false
    var photo: (photo: Int, box: Box?)? = nil
    let expanded: Bool
    var onPhoto: ((photo: Int, box: Box?)) -> Void = { _ in }
    /// Opens a copy's details (the first copy, or the one tapped in the expanded list).
    var onOpen: (Int) -> Void = { _ in }
    /// Shows or hides the list of her copies, when there's more than one.
    var onTap: () -> Void

    var body: some View {
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .top, spacing: 8) {
            Button { onOpen(items[0].releaseId) } label: {
                HStack(alignment: .top, spacing: 12) {
                    CoverImage(url: items[0].thumb.flatMap(URL.init(string:)), title: items[0].displayTitle, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(items[0].displayTitle).font(.subheadline)
                        if fromArt { FromArtNote() }
                        OwnershipBadge(style: otherPressing || formatNote != nil ? .ownAlbum : .owned,
                                       text: formatNote ?? (otherPressing ? "You have it, another pressing" : "You have it"))
                        Text(CopiesLine.text(items)).jCard()
                        ReadAs(read: read, title: items[0].displayTitle)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            if items.count > 1 {
                Button(action: onTap) {
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? "Hide your copies" : "Show your copies")
            }
            if let photo { PhotoTag(index: photo.photo) { onPhoto(photo) } }
        }
        // Her copies, each opening its own pressing.
        if expanded && items.count > 1 {
            ForEach(items, id: \.id) { copy in
                Button { onOpen(copy.releaseId) } label: {
                    HStack(spacing: 4) {
                        Text(copy.shortDescription)
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(.caption).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .padding(.leading, 56)
            }
        }
      }
    }
}

/// One record in the results: cover, name, an optional badge, the pressing, up to two reasons.
private struct FindingRow: View {
    let title: String
    let thumb: URL?
    var badge: OwnershipBadge.Style? = nil
    var badgeText: String = ""
    /// "VINYL · 1980 · EPC 83468", to hold against the sleeve.
    var detail: String? = nil
    var lines: [String] = []
    /// "From $12 on Discogs · 8 for sale", once it's been looked up.
    var price: String? = nil
    /// What was read off the photo; shown only when it says something the title doesn't.
    var read: String = ""
    var fromArt = false
    var photo: (photo: Int, box: Box?)? = nil
    var onPhoto: ((photo: Int, box: Box?)) -> Void = { _ in }
    var onTap: () -> Void
    /// "Not this one?": choose what it really is.
    var onWrong: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button(action: onTap) {
                HStack(alignment: .top, spacing: 12) {
                    CoverImage(url: thumb, title: title)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.subheadline.bold()).lineLimit(2)
                        if fromArt { FromArtNote() }
                        if let badge { OwnershipBadge(style: badge, text: badgeText) }
                        if let detail, !detail.isEmpty { Text(detail).jCard() }
                        ForEach(lines.filter { !$0.isEmpty }, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                        if let price {
                            Label(price, systemImage: "tag").font(.caption).foregroundStyle(.secondary)
                                .labelStyle(.titleAndIcon)
                        }
                        ReadAs(read: read, title: title)
                        if let onWrong {
                            Button("Not this one?", action: onWrong)
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                                .buttonStyle(.borderless)
                                .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .foregroundStyle(.primary)
            if let photo { PhotoTag(index: photo.photo) { onPhoto(photo) } }
        }
    }
}

/// "Read as: “…”", only when the read has words the matched title doesn't: that's when a wrong
/// match can be spotted, and otherwise it's noise.
private struct ReadAs: View {
    let read: String
    let title: String

    var body: some View {
        if Self.differs(read, from: title) {
            Text("Read as: “\(read)”").font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
    }

    static func differs(_ read: String, from title: String) -> Bool {
        func words(_ s: String) -> Set<String> {
            Set(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 2 })
        }
        let r = words(read)
        return !r.isEmpty && !r.isSubset(of: words(title))
    }
}

/// "Photo 2": which photo (or listing screenshot) a record is in. Tap to see it outlined.
struct PhotoTag: View {
    /// The index when there's one photo: the tag then says "Which one" rather than "Photo 1".
    static let onlyPhoto = -1
    let index: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(index == Self.onlyPhoto ? "Which one" : "Photo \(index + 1)", systemImage: "photo")
                .labelStyle(.titleAndIcon)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.background.secondary, in: Capsule())
        }
        .buttonStyle(.borderless)
        .frame(minHeight: 44)
        .accessibilityLabel(index == Self.onlyPhoto ? "Show which one in the photo" : "Show it in photo \(index + 1)")
    }
}

extension Candidate {
    /// "Vinyl · 1980 · EPC 83468".
    var pressingLine: String { pressingLine(confirmed: nil, colour: nil) }

    /// "Vinyl · 1987 · EPC 450290 1", or, when nothing on the item said which pressing it is,
    /// just the format: the year and catalogue number would be one guess among many. (The price
    /// line names the pressing it's for.)
    /// `colour`: the vinyl colour a sticker named and Discogs matched ("Vinyl · Beer Bottle Translucent").
    func pressingLine(confirmed: Bool?, colour: String?) -> String {
        // Only a known pressing's own colour is shown; a guessed pressing's colour would be a guess too.
        if confirmed == false { return [formats.first ?? "", colour ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
        let shown = colour ?? (VinylColour.isColoured(formats) ? VinylColour.name(of: formats) : nil)
        return [formats.first ?? "", shown ?? "", year, catnos.first ?? ""].filter { !$0.isEmpty && $0 != "0" }.joined(separator: " · ")
    }
}

extension CapturedPhoto: Hashable {
    static func == (a: CapturedPhoto, b: CapturedPhoto) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: - Ownership badge

/// The answer for a photo of one item.
struct VerdictCard: View {
    let verdict: ItemVerdict
    var onTap: () -> Void

    var body: some View {
        let (style, headline, detail) = Self.describe(verdict.ownership)
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                OwnershipBadge(style: style, text: headline, font: .title3.bold())
                Text(DisplayName.clean(verdict.title)).font(.headline).foregroundStyle(.primary)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(verdict.releaseId == nil)
        .sensoryFeedback(.success, trigger: verdict.title)
    }

    static func describe(_ o: Ownership) -> (OwnershipBadge.Style, String, String) {
        switch o {
        case .ownExact(let items): (.owned, "You have it", items.map(\.shortDescription).joined(separator: "; "))
        case .ownAlbum(let items): (.ownAlbum, "You have it, another pressing",
                                    "Yours: " + items.map(\.shortDescription).joined(separator: "; "))
        case .wanted: (.wanted, "On your wantlist!", "")
        case .notOwned: (.notOwned, "Not in your collection", "")
        }
    }
}

struct OwnershipBadge: View {
    enum Style { case owned, ownAlbum, wanted, pick, notOwned, unknown }
    let style: Style
    let text: String
    var font: Font = .caption.bold()

    var body: some View {
        let (icon, color): (String, Color) = switch style {
        case .owned: ("checkmark.circle.fill", Theme.owned)
        case .ownAlbum: ("checkmark.circle", Theme.otherPressing)
        case .wanted: ("star.fill", Theme.wanted)
        case .pick: ("sparkles", Theme.accent)
        case .notOwned: ("circle.dashed", .secondary)
        case .unknown: ("questionmark.circle", .secondary)
        }
        Label(text, systemImage: icon)
            .font(font)
            .foregroundStyle(color)
    }
}

extension DiscogsItem {
    var shortDescription: String {
        var parts: [String] = [primaryFormat]
        if let year { parts.append(String(year)) }
        if let catno = catnos.first { parts.append(catno) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Barcode scanning

@MainActor
@Observable
final class BarcodeCheckModel {
    struct Scan: Identifiable {
        enum State { case checking, done(Ownership, candidates: [Candidate]), notOnDiscogs, failed(String) }
        let id = UUID()
        let code: String
        var state: State
    }

    private(set) var scans: [Scan] = []
    private var seen = Set<String>()
    let index: LibraryIndex
    let discogs: DiscogsClient

    init(index: LibraryIndex, discogs: DiscogsClient) { self.index = index; self.discogs = discogs }

    func found(_ raw: String) {
        let code = raw.filter(\.isNumber)
        guard code.count >= 8, !seen.contains(code) else { return }
        seen.insert(code)
        scans.insert(Scan(code: code, state: .checking), at: 0)
        Task {
            let state: Scan.State
            do {
                let candidates = try await discogs.searchCandidates(["barcode": code])
                state = candidates.isEmpty ? .notOnDiscogs : .done(index.ownership(of: candidates), candidates: candidates)
            } catch {
                state = .failed(error.localizedDescription)
            }
            if let i = scans.firstIndex(where: { $0.code == code }) { scans[i].state = state }
        }
    }
}

struct BarcodeCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: BarcodeCheckModel
    @State private var openRelease: ReleaseRef?

    init(index: LibraryIndex, discogs: DiscogsClient) {
        _model = State(initialValue: BarcodeCheckModel(index: index, discogs: discogs))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    LiveBarcodeScanner { model.found($0) }
                } else {
                    ContentUnavailableView("Live scanning isn't available",
                                           systemImage: "barcode.viewfinder",
                                           description: Text("Allow camera access in Settings, or check a shelf photo instead."))
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.largeTitle)
                        .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5))
                }
                .padding()
                .padding(.top, 40)
                .accessibilityLabel("Close")
            }
            .frame(maxHeight: .infinity)

            List(model.scans) { scan in
                ScanRow(scan: scan) { candidates in
                    openRelease = ReleaseRef(releaseId: candidates[0].id, alternatives: candidates)
                }
            }
            .listStyle(.plain)
            .frame(height: 300)
            .overlay {
                if model.scans.isEmpty { Text("Point the camera at barcodes, one after another").foregroundStyle(.secondary) }
            }
        }
        .ignoresSafeArea(edges: .top)
        .sensoryFeedback(.success, trigger: model.scans.count)
        .crateBackground()
        .sheet(item: $openRelease) { ref in ReleaseSheet(ref: ref) }
    }
}

private struct ScanRow: View {
    let scan: BarcodeCheckModel.Scan
    var onOpen: ([Candidate]) -> Void

    var body: some View {
        HStack(spacing: 12) {
            switch scan.state {
            case .checking:
                ProgressView()
                Text("Checking \(scan.code)…").foregroundStyle(.secondary)
            case .notOnDiscogs:
                Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
                Text("\(scan.code) isn't on Discogs. Try a photo of the cover.").font(.subheadline)
            case .failed(let message):
                Image(systemName: "wifi.exclamationmark").foregroundStyle(.red)
                Text("\(message) Photos work offline.").font(.caption)
            case let .done(ownership, candidates):
                Button { onOpen(candidates) } label: {
                    HStack(spacing: 12) {
                        AsyncImage(url: candidates[0].thumbURL) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.15) }
                            .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(candidates[0].displayTitle).font(.subheadline).lineLimit(2)
                            switch ownership {
                            case .ownExact(let items):
                                OwnershipBadge(style: .owned, text: "You have it")
                                Text(items.map(\.shortDescription).joined(separator: "; ")).font(.caption).foregroundStyle(.secondary)
                            case .ownAlbum(let items):
                                OwnershipBadge(style: .ownAlbum, text: "You have it, another pressing")
                                Text("Yours: " + items.map(\.shortDescription).joined(separator: "; ")).font(.caption).foregroundStyle(.secondary)
                            case .wanted:
                                OwnershipBadge(style: .wanted, text: "On your wantlist!")
                            case .notOwned:
                                OwnershipBadge(style: .notOwned, text: "Not in your collection")
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
            }
        }
    }
}

/// VisionKit live scanner, barcodes only.
struct LiveBarcodeScanner: UIViewControllerRepresentable {
    var onBarcode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
                                           qualityLevel: .balanced,
                                           recognizesMultipleItems: true,
                                           isHighFrameRateTrackingEnabled: false,
                                           isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        DispatchQueue.main.async { try? vc.startScanning() }
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onBarcode: onBarcode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onBarcode: (String) -> Void
        init(onBarcode: @escaping (String) -> Void) { self.onBarcode = onBarcode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue { onBarcode(payload) }
            }
        }
    }
}

/// Reading a photo takes a few seconds to most of a minute, and there's no honest percentage for
/// it: the phone's own read is quick, then Gemini answers when it answers. A bar that filled and sat
/// full looked stuck, so this moves without claiming how far along it is, and says so when it's slow.
private struct ReadingStatus: View {
    let photos: Int
    @State private var slow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(slow ? "Still reading…" : photos > 1 ? "Reading \(photos) photos…" : "Reading the photo…")
                .font(.subheadline)
                .contentTransition(.opacity)
            SweepBar()
            if slow {
                Text("Big shelves take longer.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .animation(.easeInOut, value: slow)
        .task {
            try? await Task.sleep(for: .seconds(8))
            slow = true
        }
    }
}

/// A thin bar with a pink segment sweeping across it, for waits with no known length.
/// Reduce Motion gets a steady half-filled bar.
private struct SweepBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.accent.opacity(0.18))
                if reduceMotion {
                    Capsule().fill(Theme.accent).frame(width: w * 0.5)
                } else {
                    TimelineView(.animation) { t in
                        let phase = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                        let segment = w * 0.3
                        Capsule().fill(Theme.accent)
                            .frame(width: segment)
                            .offset(x: CGFloat(phase) * (w + segment) - segment)
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .accessibilityLabel("Reading")
    }
}

/// The album was named from its cover art, not printed text: say so rather than state it as fact.
private struct FromArtNote: View {
    var body: some View {
        Label("Looks like this from the cover art. Check the spine.", systemImage: "eye")
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.wanted)
    }
}


/// A row she's putting right: which one, what to search for, and the item cut from the photo.
struct Correction: Identifiable {
    let id = UUID()
    let findingId: Int
    let query: String
    let crop: UIImage?
    let wrongTitle: String?
    var format: String? = nil
}
