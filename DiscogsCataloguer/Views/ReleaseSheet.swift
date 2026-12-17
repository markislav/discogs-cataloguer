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
    let ref: ReleaseRef

    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var releaseId: Int
    @State private var summary: ReleaseSummary?
    @State private var ownedCopies = 0
    @State private var error: String?
    @State private var addingToCollection = false
    @State private var wantState: WantState = .idle
    @State private var addedFolder: String?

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
                            if !format.isEmpty {
                                Label("Showing the \(format) release", systemImage: formatIcon(format))
                                    .font(.headline)
                                    .foregroundStyle(Theme.accent)
                            }
                            Button { addingToCollection = true } label: {
                                Label("Bought it: add to collection", systemImage: "plus.circle.fill")
                            }
                            wantButton
                            Link(destination: summary.webURL) { Label("Open on Discogs", systemImage: "safari") }
                        } footer: {
                            if ownedCopies > 0 { Text("You already have \(ownedCopies) of this exact release.") }
                        }
                    }

                    if ref.alternatives.count > 1 {
                        Section("\(ref.alternatives.count) pressings share this barcode") {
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
                    if !summary.identifiers.isEmpty {
                        Section("Barcode & runout") {
                            ForEach(summary.identifiers, id: \.self) { Text($0).font(.caption.monospaced()) }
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
            summary = try await discogs.releaseSummary(id)
            ownedCopies = (try? await discogs.ownedCopies(username: settings.username, releaseId: id)) ?? 0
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
