import SwiftUI
import CatalogCore

/// What to open from a check result.
struct ReleaseRef: Identifiable, Hashable {
    let releaseId: Int
    /// Other releases sharing the same barcode, so the owner can switch pressing.
    var alternatives: [Candidate] = []
    var id: Int { releaseId }
    static func == (a: ReleaseRef, b: ReleaseRef) -> Bool { a.releaseId == b.releaseId }
    func hash(into h: inout Hasher) { h.combine(releaseId) }
}

/// A release found while checking: see it, then "Bought it" (add to collection) or "Add to wantlist".
struct ReleaseSheet: View {
    @State private var showIdentifiers = false
    let ref: ReleaseRef

    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(PlayLogStore.self) private var playLog
    @Environment(\.dismiss) private var dismiss
    @State private var releaseId: Int
    @State private var summary: ReleaseSummary?
    @State private var ownedCopies = 0
    /// She owns this exact release (from Discogs, or her collection on the phone when offline).
    private var haveIt: Bool {
        ownedCopies > 0 || owns(releaseId)
    }
    private func owns(_ id: Int) -> Bool {
        if case .ownExact = library.index.ownership(releaseId: id, masterId: nil) { return true }
        return false
    }
    @State private var error: String?
    @State private var addingToCollection = false
    @State private var wantState: WantState = .idle
    @State private var addedFolder: String?
    /// The album's vinyl pressings, for its colour variants (loaded once per album).
    @State private var versions: [Candidate] = []
    @State private var versionsFor: Int?

    enum WantState: Equatable { case idle, saving, done, failed(String) }

    init(ref: ReleaseRef) {
        self.ref = ref
        _releaseId = State(initialValue: ref.releaseId)
    }

    var body: some View {
        NavigationStack {
            List {
                if let summary {
                    Section { ReleaseHeader(release: summary) }

                    if let addedFolder {
                        Section {
                            Label("Added to your collection (\(addedFolder))", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(Theme.owned)
                        }
                    } else {
                        Section {
                            // The same album comes on CD, vinyl and tape: make the format of this
                            // release hard to miss before it's added.
                            let format = summary.formats.first?.components(separatedBy: ",").first?
                                .trimmingCharacters(in: .whitespaces) ?? ""
                            if haveIt {
                                // She owns this exact release: say that first, not "Bought it".
                                Label(ownedCopies > 1 ? "In your collection (\(ownedCopies) copies)" : "In your collection",
                                      systemImage: "checkmark.seal.fill")
                                    .font(.headline)
                                    .foregroundStyle(Theme.owned)
                            }
                            if !format.isEmpty {
                                Label(haveIt ? "The \(format.lowercasedFormat) release" : "Showing the \(format.lowercasedFormat) release",
                                      systemImage: formatIcon(format))
                                    .font(haveIt ? .subheadline : .headline)
                                    .foregroundStyle(haveIt ? Color.secondary : Theme.accent)
                            }
                            if let colour = colour(of: summary) {
                                Label(colour, systemImage: "paintpalette.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Self.swatch(colour) ?? Theme.accent)
                            }
                            if haveIt {
                                let playing = playLog.nowPlaying?.releaseId == summary.id
                                Button {
                                    Task { await playLog.start(summary.id, settings: settings) }
                                } label: {
                                    Label(playing ? "Playing now" : "Playing it now", systemImage: playing ? "waveform" : "play.circle.fill")
                                }
                                .disabled(playing)
                            }
                            Button { addingToCollection = true } label: {
                                Label(haveIt ? "Add another copy" : "Bought it: add to collection",
                                      systemImage: haveIt ? "plus.circle" : "plus.circle.fill")
                            }
                            if !haveIt { wantButton }
                            Link(destination: summary.webURL) { Label("Open on Discogs", systemImage: "safari") }
                        }
                    }

                    if ref.alternatives.count > 1 {
                        // Not always from a barcode: a cover photo's search gives these too.
                        Section("\(ref.alternatives.count) pressings it could be") {
                            ForEach(ref.alternatives) { c in
                                Button { Task { await load(c.id) } } label: {
                                    HStack {
                                        Text([c.country, c.year, c.catnos.first ?? "", c.formatLine].filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.caption)
                                        Spacer()
                                        if c.id == releaseId { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                    }
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                    }
                    colourVariants

                    if !summary.identifiers.isEmpty {
                        // Collapsed: Touch has 36 of these, a screen-filling list she rarely needs in a shop.
                        Section {
                            DisclosureGroup("Barcode & runout (\(summary.identifiers.count))", isExpanded: $showIdentifiers) {
                                ForEach(summary.identifiers, id: \.self) { Text($0).font(.caption.monospaced()) }
                            }
                        } footer: {
                            if !showIdentifiers { Text("To tell pressings apart, match the runout scratched near the label.") }
                        }
                    }
                } else if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(isPresented: $addingToCollection) {
                if let summary {
                    AddToCollectionForm(settings: settings, discogs: settings.discogs(), summary: summary,
                                        ownedCopies: ownedCopies, source: "check") { folder in
                        addedFolder = folder
                        addingToCollection = false
                    }
                }
            }
            .task { await load(releaseId) }
        }
    }

    /// Every coloured pressing of the album, most wanted first: tap one to see it.
    @ViewBuilder private var colourVariants: some View {
        let coloured = versions.filter { VinylColour.isColoured($0.formats) }
            .sorted { ($0.want ?? 0) > ($1.want ?? 0) }
        if !coloured.isEmpty {
            Section {
                ForEach(coloured.prefix(25)) { c in
                    Button { Task { await load(c.id) } } label: {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Self.swatch(VinylColour.describe(c.formats)) ?? Color.secondary.opacity(0.3))
                                .overlay(Circle().strokeBorder(.secondary.opacity(0.4), lineWidth: 0.5))
                                .frame(width: 22, height: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(VinylColour.describe(c.formats)).font(.subheadline)
                                Text([c.country, c.year, c.catnos.first ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                                variantTag(c)
                            }
                            Spacer()
                            if c.id == releaseId {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            } else if let want = c.want, want > 0 {
                                Text("\(want.formatted()) want").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            } header: {
                Text(coloured.count == 1 ? "1 colour variant" : "\(coloured.count) colour variants")
            } footer: {
                let plain = versions.filter { v in !coloured.contains { $0.id == v.id } }
                let mine = plain.filter { owns($0.id) }.count
                if !plain.isEmpty {
                    Text("Plus \(plain.count) black \(plain.count == 1 ? "pressing" : "pressings")"
                         + (mine == 1 ? ", one of them yours" : mine > 1 ? ", \(mine) of them yours" : "")
                         + ". Most wanted first.")
                }
            }
        }
    }

    /// "You have this one" / "On your wantlist" for a pressing.
    @ViewBuilder private func variantTag(_ c: Candidate) -> some View {
        switch library.index.ownership(releaseId: c.id, masterId: nil) {
        case .ownExact:
            Label("You have this one", systemImage: "checkmark.circle.fill").font(.caption2).foregroundStyle(Theme.owned)
        case .wanted:
            Label("On your wantlist", systemImage: "star.fill").font(.caption2).foregroundStyle(Theme.wanted)
        default:
            EmptyView()
        }
    }

    private func colour(of summary: ReleaseSummary) -> String? {
        let parts = summary.formats.flatMap { $0.components(separatedBy: ", ") }
        return VinylColour.isColoured(parts) ? VinylColour.name(of: parts) : nil
    }

    /// A dot of roughly the right colour, from the first colour word in the name.
    /// A colour for Discogs' colour text ("Red Translucent" → red). Also used by Cover Flow.
    static func swatch(_ name: String) -> Color? {
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        let table: [(Set<String>, Color)] = [
            (["red", "ruby", "crimson", "scarlet", "cherry", "blood", "oxblood", "burgundy", "maroon"], .red),
            (["blue", "cobalt", "sapphire", "navy", "sky", "ocean", "sea", "cyan", "aqua", "turquoise", "teal"], .blue),
            (["green", "emerald", "jade", "mint", "lime", "olive", "forest", "seafoam", "coke"], .green),
            (["yellow", "lemon", "mustard", "honey"], .yellow),
            (["gold", "amber", "beer", "caramel", "bronze", "copper"], .orange.opacity(0.8)),
            (["orange", "tangerine", "peach", "coral", "rust"], .orange),
            (["purple", "violet", "lilac", "lavender", "indigo", "magenta"], .purple),
            (["pink", "rose", "bubblegum"], .pink),
            (["white", "cream", "bone", "ivory", "milky", "pearl", "opal"], Color(white: 0.96)),
            (["silver", "grey", "gray", "smoke", "smoky"], .gray),
            (["brown", "tan", "sand", "beige"], .brown),
            (["clear", "transparent", "crystal", "glass"], Color.secondary.opacity(0.15)),
            (["black"], .black),
        ]
        for w in words { if let hit = table.first(where: { $0.0.contains(w) }) { return hit.1 } }
        return nil
    }

    @ViewBuilder private var wantButton: some View {
        switch wantState {
        case .done:
            Label("On your wantlist", systemImage: "star.fill").foregroundStyle(Theme.wanted)
        case .saving:
            HStack { ProgressView(); Text("Adding to wantlist…") }
        case .failed(let message):
            Text(message).foregroundStyle(.red).font(.caption)
        case .idle:
            Button { Task { await addToWantlist() } } label: {
                Label("Not today: add to wantlist", systemImage: "star")
            }
        }
    }

    private func load(_ id: Int) async {
        releaseId = id
        summary = nil
        error = nil
        let discogs = settings.discogs()
        do {
            let loaded = try await discogs.releaseSummary(id)
            summary = loaded
            ownedCopies = (try? await discogs.ownedCopies(username: settings.username, releaseId: id)) ?? 0
            // Vinyl only: an album's colour variants (one more request, once per album).
            let vinyl = loaded.formats.contains { $0.hasPrefix("Vinyl") || $0.contains("Vinyl") }
            if vinyl, let master = loaded.masterId, versionsFor != master {
                versionsFor = master
                versions = (try? await discogs.masterVersions(master, artist: loaded.artists)) ?? []
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func addToWantlist() async {
        guard let summary else { return }
        wantState = .saving
        do {
            try await settings.discogs().addToWantlist(username: settings.username, releaseId: summary.id)
            library.recordAdded(summary, kind: .wantlist)
            wantState = .done
        } catch {
            wantState = .failed(error.localizedDescription)
        }
    }

    private func formatIcon(_ format: String) -> String {
        switch format.lowercased() {
        case "cd", "cdr", "sacd": return "opticaldisc"
        case "vinyl", "lp": return "record.circle"
        case "cassette": return "recordingtape"
        case "dvd", "blu-ray": return "play.rectangle"
        default: return "square.stack"
        }
    }
}

private extension String {
    /// "Vinyl" → "vinyl"; CD and DVD stay capitals (the copy rules).
    var lowercasedFormat: String { ["CD", "DVD"].contains(self) ? self : lowercased() }
}
