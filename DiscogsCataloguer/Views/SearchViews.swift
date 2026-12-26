import SwiftUI
import CatalogCore

/// A spine the phone misread, for her to correct.
struct SpineFix: Identifiable {
    let id = UUID()
    let text: String

    /// Readable version of what the phone read: no catalogue-number junk or stray symbols.
    static func clean(_ text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).filter { w in
            w.contains(where: \.isLetter) && !w.contains(where: \.isNumber)
        }
        let joined = words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return joined.isEmpty ? text : joined
    }
}

/// Edit what the phone read, then see matches in her collection and on Discogs.
struct SpineFixSheet: View {
    let fix: SpineFix
    var onOpen: (ReleaseRef) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Fix what the phone read, then pick the right one.").font(.subheadline).foregroundStyle(.secondary)
                    SearchField(text: $query, prompt: "Artist and title")
                    SearchResults(query: query, autoSearchDiscogs: true, onOpen: onOpen)
                }
                .padding()
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Fix this spine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { if query.isEmpty { query = SpineFix.clean(fix.text) } }
        }
    }
}

/// "Not this one?" on a result row: the item from the photo, a search that starts from the
/// artist that was read, and a tap on the right record puts it in the row.
struct NotThisSheet: View {
    let query: String
    let crop: UIImage?
    let wrongTitle: String?
    var onChoose: (Candidate) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let crop {
                        Image(uiImage: crop).resizable().scaledToFit().frame(maxHeight: 220)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("This item in your photo")
                    }
                    if let wrongTitle {
                        Text("Not \(wrongTitle)? Tap the one it is.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    SearchField(text: $text, prompt: "Artist and title")
                    SearchResults(query: text, autoSearchDiscogs: true, onChoose: onChoose)
                }
                .padding()
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Which one is it?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { if text.isEmpty { text = query } }
        }
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.raised, in: Capsule())
    }
}

/// Her collection first (instant, offline), then Discogs on request (or automatically).
struct SearchResults: View {
    let query: String
    var autoSearchDiscogs = false
    /// Set when choosing a release for something (a wrong row), rather than opening it.
    var onChoose: ((Candidate) -> Void)? = nil
    var onOpen: (ReleaseRef) -> Void = { _ in }

    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var store
    @State private var remote: [Candidate] = []
    @State private var remoteQuery = ""
    @State private var searching = false
    @State private var error: String?

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let local = store.index.search(trimmed, limit: 25)
        VStack(alignment: .leading, spacing: 10) {
            if onChoose != nil {
                EmptyView()
            } else if !local.isEmpty {
                Text("In your crate").font(.footnote.bold()).foregroundStyle(.secondary)
                ForEach(local, id: \.id) { item in
                    Button { onOpen(ReleaseRef(releaseId: item.releaseId)) } label: {
                        ResultRow(title: item.displayTitle, thumb: item.thumb.flatMap(URL.init(string:)),
                                  badge: item.kind == .collection ? .owned : .wanted,
                                  badgeText: item.kind == .collection ? "In collection" : "On your wantlist",
                                  detail: item.shortDescription)
                    }
                    .buttonStyle(.plain)
                }
            } else if trimmed.count >= 2 {
                Text("Not in your collection or wantlist.").font(.subheadline).foregroundStyle(.secondary)
            }

            if trimmed.count >= 2 {
                if remoteQuery == trimmed {
                    if !remote.isEmpty {
                        Text("On Discogs").font(.footnote.bold()).foregroundStyle(.secondary).padding(.top, 6)
                    }
                    ForEach(remote) { c in
                        let ownership = store.index.ownership(of: [c])
                        Button { if let onChoose { onChoose(c) } else { onOpen(ReleaseRef(releaseId: c.id)) } } label: {
                            ResultRow(title: c.displayTitle, thumb: c.thumbURL, badge: style(ownership), badgeText: label(ownership),
                                      detail: [c.formats.first, c.country, c.year, c.catnos.first].compactMap { $0 }
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        }
                        .buttonStyle(.plain)
                    }
                    if remote.isEmpty && !searching { Text("Nothing on Discogs either.").font(.caption).foregroundStyle(.secondary) }
                } else if searching {
                    HStack { ProgressView(); Text("Searching Discogs…").foregroundStyle(.secondary) }
                } else {
                    Button { Task { await searchDiscogs(trimmed) } } label: {
                        Label("Search Discogs for “\(trimmed)”", systemImage: "globe")
                    }
                    .buttonStyle(.bordered)
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
            }
        }
        .task(id: trimmed) {
            guard autoSearchDiscogs, trimmed.count >= 2 else { return }
            try? await Task.sleep(for: .milliseconds(500))      // wait for typing to pause
            if !Task.isCancelled { await searchDiscogs(trimmed) }
        }
    }

    private func searchDiscogs(_ q: String) async {
        searching = true
        error = nil
        defer { searching = false }
        do {
            remote = try await settings.discogs().searchCandidates(["q": q, "per_page": onChoose == nil ? "15" : "40"])
            remoteQuery = q
        } catch {
            self.error = "Couldn't reach Discogs. Check your signal and try again."
        }
    }

    private func style(_ o: Ownership) -> OwnershipBadge.Style {
        switch o { case .ownExact: .owned; case .ownAlbum: .ownAlbum; case .wanted: .wanted; case .notOwned: .notOwned }
    }
    private func label(_ o: Ownership) -> String {
        switch o {
        case .ownExact: "In collection"
        case .ownAlbum: "Have this album, another pressing"
        case .wanted: "On your wantlist"
        case .notOwned: "Not in your collection"
        }
    }
}

private struct ResultRow: View {
    let title: String
    let thumb: URL?
    let badge: OwnershipBadge.Style
    let badgeText: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: thumb, title: title, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).lineLimit(2)
                OwnershipBadge(style: badge, text: badgeText)
                if !detail.isEmpty { Text(detail).jCard() }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
