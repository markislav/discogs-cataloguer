import SwiftUI
import SwiftData

struct HistoryView: View {
    @Query(sort: \CatalogEntry.addedAt, order: .reverse) private var entries: [CatalogEntry]
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView("Nothing catalogued yet", systemImage: "opticaldisc",
                                           description: Text("Items you add to Discogs from this app appear here."))
                } else {
                    List {
                        ForEach(entries) { entry in
                            Link(destination: entry.webURL) {
                                HStack(spacing: 12) {
                                    AsyncImage(url: entry.thumbURL.flatMap(URL.init(string:))) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Color.secondary.opacity(0.15)
                                    }
                                        .frame(width: 56, height: 56)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.title).font(.headline).lineLimit(1)
                                        Text(entry.artists).font(.subheadline).lineLimit(1)
                                        Text([entry.labelLine, entry.country, entry.year.map(String.init)].compactMap { $0 }
                                                .filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        Text("\(entry.folderName) · \(entry.addedAt.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption2).foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                        .onDelete { offsets in
                            for index in offsets { context.delete(entries[index]) }
                        }
                    }
                }
            }
            .navigationTitle("Catalogued")
        }
    }
}
