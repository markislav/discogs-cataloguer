import SwiftUI
import SwiftData
import CatalogCore

struct HistoryView: View {
    @Query(sort: \CatalogEntry.addedAt, order: .reverse) private var entries: [CatalogEntry]
    @Environment(\.modelContext) private var context
    @Environment(LibraryStore.self) private var store
    @State private var openRelease: ReleaseRef?

    /// Entries grouped by the day they were added, newest day first.
    private var days: [(day: Date, entries: [CatalogEntry])] {
        let calendar = Calendar.current
        var groups: [(day: Date, entries: [CatalogEntry])] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.addedAt)
            if let last = groups.indices.last, groups[last].day == day {
                groups[last].entries.append(entry)
            } else {
                groups.append((day, [entry]))
            }
        }
        return groups
    }

    var body: some View {
        NavigationStack {
            List {
                if store.stats.records > 0 {
                    Section {
                        StereoView(items: store.library.items) { openRelease = ReleaseRef(releaseId: $0.releaseId) }
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                            .listRowBackground(Color.clear)
                    }
                    Section {
                        CrateStatsCard(stats: store.stats)
                            .listRowBackground(Theme.card)
                    } header: {
                        Text("Your crate")
                    }
                }
                if entries.isEmpty {
                    Section {
                        ContentUnavailableView("Nothing added yet", systemImage: "opticaldisc",
                                               description: Text("Records you add from the Add tab show up here."))
                            .listRowBackground(Color.clear)
                    }
                } else {
                    ForEach(days, id: \.day) { group in
                        Section(dayTitle(group.day)) {
                            ForEach(group.entries) { entry in
                                row(entry)
                            }
                            .onDelete { offsets in
                                for index in offsets { context.delete(group.entries[index]) }
                            }
                        }
                    }
                }
            }
            .crateBackground()
            .navigationTitle("My crate")
            .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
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
                    Text("\(entry.folderName) · \(entry.addedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
        .foregroundStyle(.primary)
        .listRowBackground(Theme.card)
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}
