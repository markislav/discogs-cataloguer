import SwiftUI
import SwiftData
import CatalogCore

/// The My crate tab: straight onto the stats, with what she's added through the app near the bottom.
struct HistoryView: View {
    @Environment(LibraryStore.self) private var store

    var body: some View {
        NavigationStack {
            if store.stats.records > 0 {
                CrateStatsView(stats: store.stats)
            } else {
                ContentUnavailableView("Your crate is empty", systemImage: "opticaldisc",
                                       description: Text("Connect Discogs in Settings, or add records from the Add tab."))
                    .crateBackground()
                    .navigationTitle("My crate")
            }
        }
    }
}

/// Records added through the app, newest first, as one section of the stats page. Hidden when empty.
struct AppAddedSection: View {
    @Query(sort: \CatalogEntry.addedAt, order: .reverse) private var entries: [CatalogEntry]
    @Environment(\.modelContext) private var context
    @State private var showAll = false

    var body: some View {
        if !entries.isEmpty {
            let shown = showAll ? entries : Array(entries.prefix(5))
            Section {
                ForEach(shown) { entry in row(entry) }
                    .onDelete { offsets in for i in offsets { context.delete(shown[i]) } }
                if entries.count > 5 {
                    Button(showAll ? "Show fewer" : "Show all \(entries.count)") { withAnimation { showAll.toggle() } }
                        .font(.subheadline)
                }
            } header: {
                Text("Added with the app")
            }
        }
    }

    private func row(_ entry: CatalogEntry) -> some View {
        Link(destination: entry.webURL) {
            HStack(spacing: 12) {
                CoverImage(url: entry.thumbURL.flatMap(URL.init(string:)), title: entry.title, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title).font(.headline).lineLimit(1)
                    Text(DisplayName.clean(entry.artists)).font(.subheadline).lineLimit(1)
                    Text([entry.labelLine, entry.country, entry.year.map(String.init)].compactMap { $0 }
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                        .jCard().lineLimit(1)
                    Text("\(entry.folderName) · \(entry.addedAt.formatted(.dateTime.day().month().hour().minute()))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(.primary)
        .listRowBackground(Theme.card)
    }

}
