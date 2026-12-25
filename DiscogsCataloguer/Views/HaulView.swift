import SwiftUI
import SwiftData
import CatalogCore

// MARK: - Session

/// One haul: a flat-lay photo split into items, identified, reviewed, then added in one go.
@MainActor
@Observable
final class HaulSession: Identifiable, Hashable {
    struct Row: Identifiable {
        let id = UUID()
        let crop: UIImage
        let region: HaulRegion
        /// What Gemini read on it, when the photo went to Gemini.
        var seen: SeenItem?
        var status: HaulStatus?            // nil while still being looked up
        var ownership: Ownership = .notOwned
        var ticked = false
        var added = false
        var error: String?

        /// The release that would be added (a pick, or the best guess while choosing).
        var release: Candidate? {
            switch status {
            case .identified(let c): c
            case .choose(let options): options.first
            default: nil
            }
        }
        var canAdd: Bool { if case .identified = status { return !added }; return false }
    }

    enum Phase: Equatable { case reading, identifying(done: Int, of: Int), ready, adding(done: Int, of: Int) }

    let photo: CapturedPhoto
    private(set) var rows: [Row] = []
    private(set) var phase: Phase = .reading
    private(set) var aiCost: Double = 0
    /// "Gemini read this photo", or why it couldn't.
    private(set) var readNote: String?
    @ObservationIgnored private var started = false

    nonisolated static func == (a: HaulSession, b: HaulSession) -> Bool { a === b }
    nonisolated func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    init(photo: CapturedPhoto) {
        // A letterboxed screenshot showed the haul tiny, with Gemini's boxes in the black bars' frame.
        self.photo = CapturedPhoto(label: photo.label, image: ImageTools.withoutBars(photo.image))
    }

    var tickedCount: Int { rows.filter { $0.ticked && $0.canAdd }.count }
    var addedCount: Int { rows.filter(\.added).count }

    func start(settings: AppSettings, store: LibraryStore) async {
        guard !started else { return }
        started = true
        // Gemini first: one request lists every item and where it is. The phone's own reading
        // splits the photo itself if Gemini isn't set up or can't help.
        var seen: [SeenItem]?
        if let reader = settings.seenItemsReader() {
            let result = await ImageTools.seenItems(photo.image, reader: reader, kind: .haul)
            seen = result.items
            readNote = result.items != nil ? "Gemini read this photo · free" : result.error
        }
        let found = await ImageTools.haulRead(photo.image, seen: seen)
        rows = found.map { Row(crop: $0.crop, region: $0.region, seen: $0.seen) }
        phase = .identifying(done: 0, of: rows.count)

        let discogs = settings.discogs()
        let readers = settings.photoReaders()
        for i in rows.indices {
            let region = rows[i].region
            // AI helpers only for items with no barcode (barcoded ones just need a pressing picked),
            // and not again for items Gemini has already read.
            let useReaders = region.barcodes.isEmpty && rows[i].seen == nil ? readers : []
            var input: PhotoInput?
            if !useReaders.isEmpty {
                input = await ImageTools.photoInputs([CapturedPhoto(label: "Front cover", image: rows[i].crop)]).first
            }
            do {
                var (status, cost) = try await HaulIdentifier.identify(region, discogs: discogs, readers: useReaders, photo: input,
                                                                     seen: rows[i].seen)
                // Read from the whole photo but not found: one more look, at just this item close up.
                if case .notFound = status, useReaders.isEmpty, !readers.isEmpty, region.barcodes.isEmpty,
                   let closeUp = await ImageTools.photoInputs([CapturedPhoto(label: "Front cover", image: rows[i].crop)]).first {
                    let (again, more) = try await HaulIdentifier.identify(region, discogs: discogs, readers: readers, photo: closeUp)
                    cost += more
                    if case .notFound = again {} else { status = again }
                }
                aiCost += cost
                set(status, at: i, store: store)
            } catch {
                rows[i].status = .notFound
                rows[i].error = error.localizedDescription
            }
            phase = .identifying(done: i + 1, of: rows.count)
        }
        phase = .ready
    }

    /// The owner chose a pressing (or identified an unknown item).
    func pick(_ candidate: Candidate, for rowId: Row.ID, store: LibraryStore) {
        guard let i = rows.firstIndex(where: { $0.id == rowId }) else { return }
        rows[i].error = nil
        set(.identified(candidate), at: i, store: store)
    }

    func toggle(_ rowId: Row.ID) {
        guard let i = rows.firstIndex(where: { $0.id == rowId }), rows[i].canAdd else { return }
        rows[i].ticked.toggle()
    }

    private func set(_ status: HaulStatus, at i: Int, store: LibraryStore) {
        rows[i].status = status
        switch status {
        case .identified(let c): rows[i].ownership = store.index.ownership(of: [c])
        case .choose(let options): rows[i].ownership = store.index.ownership(of: options)
        case .notFound: rows[i].ownership = .notOwned
        }
        // Ready items are ticked, unless she already has this album (thrift hauls often hold a second copy).
        if case .identified = status {
            switch rows[i].ownership {
            case .ownExact, .ownAlbum: rows[i].ticked = false
            default: rows[i].ticked = true
            }
        }
    }

    /// Adds every ticked item. Failures stay ticked, with the error shown, so they can be retried.
    func addTicked(folderId: Int, folderName: String, settings: AppSettings, store: LibraryStore, context: ModelContext) async {
        let todo = rows.indices.filter { rows[$0].ticked && rows[$0].canAdd }
        guard !todo.isEmpty else { return }
        let discogs = settings.discogs()
        phase = .adding(done: 0, of: todo.count)
        for (n, i) in todo.enumerated() {
            guard let release = rows[i].release else { continue }
            do {
                let instance = try await discogs.addToCollection(username: settings.username, folderId: folderId, releaseId: release.id)
                rows[i].added = true
                rows[i].ticked = false
                rows[i].error = nil
                if let summary = try? await discogs.releaseSummary(release.id) {
                    store.recordAdded(summary)
                    context.insert(CatalogEntry(release: summary.lite, folderName: folderName, instanceId: instance,
                                                confidence: "haul"))
                }
            } catch {
                rows[i].error = error.localizedDescription
            }
            phase = .adding(done: n + 1, of: todo.count)
        }
        settings.defaultFolderId = folderId
        phase = .ready
    }
}

// MARK: - Review screen

struct HaulView: View {
    let session: HaulSession
    var onFinished: () -> Void

    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var store
    @Environment(\.modelContext) private var context
    @State private var folders: [DiscogsFolder] = []
    @State private var folderId = 1
    @State private var choosing: HaulSession.Row?
    @State private var identifying: IdentifyViewModel?
    @State private var viewing: PhotoViewerRequest?

    var body: some View {
        List {
            Section {
                Button { viewing = PhotoViewerRequest(images: [session.photo.image], start: 0) } label: {
                    Image(uiImage: session.photo.image).resizable().scaledToFit()
                        .frame(maxHeight: 220).frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open the photo")
                statusLine
            }

            if !session.rows.isEmpty {
                Section {
                    ForEach(session.rows) { row in
                        HaulRowView(row: row, onToggle: { session.toggle(row.id) }, onOpen: { open(row) })
                    }
                } header: {
                    Text("\(session.rows.count) items found")
                } footer: {
                    Text("Tick what to add. Items you already have start unticked. Missing one? Add it on its own with the photo options above.")
                }
            } else if session.phase == .ready {
                Section {
                    Text("Couldn't find separate items in this photo. Lay them flat on a plain surface with gaps between them, and take the photo from directly above.")
                        .foregroundStyle(.secondary)
                }
            }

            if !folders.isEmpty, session.tickedCount > 0 {
                Section("Folder") {
                    Picker("Add to", selection: $folderId) {
                        ForEach(folders.filter { $0.id != 0 }) { Text($0.name).tag($0.id) }
                    }
                }
            }
        }
        .crateBackground()
        .navigationTitle("Your haul")
        .fullScreenCover(item: $viewing) { PhotoViewer(request: $0) }
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { addBar }
        .sheet(item: $choosing) { row in
            PressingPicker(row: row) { picked in
                session.pick(picked, for: row.id, store: store)
                choosing = nil
            }
        }
        .navigationDestination(item: $identifying) { model in
            IdentifyView(model: model, onFinished: { identifying = nil })
        }
        .task { await session.start(settings: settings, store: store) }
        .task {
            folderId = settings.defaultFolderId
            folders = (try? await settings.discogs().folders(username: settings.username)) ?? []
            if !folders.contains(where: { $0.id == folderId }) { folderId = 1 }
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch session.phase {
        case .reading:
            HStack { ProgressView(); Text("Finding items in the photo…").foregroundStyle(.secondary) }
        case let .identifying(done, total):
            ProgressView(value: Double(done), total: Double(max(total, 1))) {
                Text("Identifying \(done) of \(total)…").font(.subheadline)
            }
        case let .adding(done, total):
            ProgressView(value: Double(done), total: Double(max(total, 1))) {
                Text("Adding \(done) of \(total)…").font(.subheadline)
            }
        case .ready:
            let ready = session.rows.filter { if case .identified = $0.status { return true }; return false }.count
            let choose = session.rows.filter { if case .choose = $0.status { return true }; return false }.count
            let unknown = session.rows.filter { $0.status == .notFound }.count
            VStack(alignment: .leading, spacing: 2) {
                Text([session.addedCount > 0 ? "\(session.addedCount) added" : nil,
                      "\(ready - session.addedCount) ready",
                      choose > 0 ? "\(choose) to pick a pressing" : nil,
                      unknown > 0 ? "\(unknown) not identified" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                if let note = session.readNote {
                    Text(note).font(.caption2).foregroundStyle(.secondary)
                }
                if session.aiCost > 0 {
                    Text(String(format: "Claude photo reads: $%.4f", session.aiCost)).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var addBar: some View {
        let count = session.tickedCount
        let busy: Bool = { if case .adding = session.phase { return true }; return false }()
        if count > 0 || session.addedCount > 0 {
            VStack(spacing: 6) {
                if count > 0 {
                    Button {
                        let name = folders.first { $0.id == folderId }?.name ?? "Uncategorized"
                        Task { await session.addTicked(folderId: folderId, folderName: name, settings: settings,
                                                       store: store, context: context) }
                    } label: {
                        Text(busy ? "Adding…" : "Add \(count) to collection").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(busy || session.phase != .ready)
                } else {
                    Button("Done", action: onFinished).buttonStyle(.bordered).controlSize(.large)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func open(_ row: HaulSession.Row) {
        switch row.status {
        case .choose: choosing = row
        case .notFound:
            // The usual identify flow on the cropped item (type details, or Claude if it's on).
            let model = IdentifyViewModel(settings: settings)
            model.onPick = { [weak session, store] picked in
                session?.pick(picked, for: row.id, store: store)
                identifying = nil
            }
            identifying = model
            model.start(photos: [CapturedPhoto(label: "Front cover", image: row.crop)], format: .auto)
        default: break
        }
    }
}

extension HaulSession.Row: Hashable {
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

private struct HaulRowView: View {
    let row: HaulSession.Row
    var onToggle: () -> Void
    var onOpen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(uiImage: row.crop).resizable().scaledToFill()
                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 6))

            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.release?.displayTitle ?? firstLine).font(.subheadline).lineLimit(2)
                        .foregroundStyle(.primary)
                    statusBadge
                    if let r = row.release, row.status != nil {
                        Text([r.country, r.year, r.catnos.first].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let error = row.error { Text(error).font(.caption).foregroundStyle(.red) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            if row.canAdd {
                Button(action: onToggle) {
                    Image(systemName: row.ticked ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(row.ticked ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.ticked ? "Will be added" : "Won't be added")
            } else if row.added {
                Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(Theme.owned)
                    .accessibilityLabel("Added")
            }
        }
    }

    private var firstLine: String {
        row.seen.map(\.display).flatMap { $0.isEmpty ? nil : $0 }
            ?? row.region.text.split(separator: "\n").first.map(String.init) ?? (row.region.barcodes.first ?? "Item")
    }

    @ViewBuilder private var statusBadge: some View {
        switch row.status {
        case nil:
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Looking up…") }
                .font(.caption).foregroundStyle(.secondary)
        case .choose(let options):
            OwnershipBadge(style: .unknown, text: options.count == 1 ? "Check the pressing: tap" : "\(options.count) pressings fit: tap to pick")
        case .notFound:
            OwnershipBadge(style: .unknown, text: "Not identified: tap to fix")
        case .identified:
            if row.added {
                OwnershipBadge(style: .owned, text: "Added")
            } else {
                switch row.ownership {
                case .ownExact: OwnershipBadge(style: .owned, text: "Already in collection")
                case .ownAlbum: OwnershipBadge(style: .ownAlbum, text: "Have this album, another pressing")
                case .wanted: OwnershipBadge(style: .wanted, text: "On your wantlist!")
                case .notOwned: OwnershipBadge(style: .notOwned, text: "Ready to add")
                }
            }
        }
    }
}

/// Pick which pressing this item is, from the ones its barcode or cover fit.
private struct PressingPicker: View {
    let row: HaulSession.Row
    var onPick: (Candidate) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Image(uiImage: row.crop).resizable().scaledToFit().frame(maxHeight: 200)
                        .frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 8))
                    Text("Which one is your copy? Check the country, catalogue number and year printed on it.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if case .choose(let options) = row.status {
                        let diff = Candidate.differences(options)
                        let extras = Candidate.differences(options, basics: false)
                        if options.count > 1, options.allSatisfy({ (diff[$0.id] ?? "").isEmpty }) {
                            // Discogs lists them as separate releases but nothing tells them apart.
                            Text("Discogs has no difference between these. Any of them is fine.")
                                .font(.subheadline.weight(.semibold))
                            Button("Use the first one") { if let first = options.first { onPick(first) } }
                                .buttonStyle(.borderedProminent)
                        }
                        ForEach(options) { c in CandidateRow(candidate: c, prominent: false, difference: extras[c.id]) { onPick(c) } }
                    }
                }
                .padding()
            }
            .navigationTitle("Pick the pressing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
