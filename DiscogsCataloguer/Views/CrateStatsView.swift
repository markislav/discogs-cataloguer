import SwiftUI
import Charts
import CatalogCore

/// A small "your crate at a glance" card that opens the full stats.
struct CrateStatsCard: View {
    let stats: CrateStats

    var body: some View {
        NavigationLink {
            CrateStatsView(stats: stats)
        } label: {
            HStack(spacing: 16) {
                Tile(value: stats.records, label: "records")
                Tile(value: stats.artists, label: "artists")
                Tile(value: stats.addedLast30Days, label: "added in 30 days")
            }
            .padding(.vertical, 4)
        }
    }

    private struct Tile: View {
        let value: Int, label: String
        var body: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(value.formatted()).font(.title2.bold()).foregroundStyle(Theme.accent)
                Text(label).jCard()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct CrateStatsView: View {
    let stats: CrateStats

    @Environment(LibraryStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var openRelease: ReleaseRef?
    @State private var value: CollectionValue?
    @State private var shareImage: Image?

    private var items: [DiscogsItem] { store.library.items }
    private var wants: [DiscogsItem] {
        var seen = Set<Int>()
        return items.filter { $0.kind == .wantlist && seen.insert($0.releaseId).inserted }
    }

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    big(stats.records, "records", detail: stats.copies > stats.records ? "\(stats.copies) copies" : nil)
                    big(stats.artists, "artists")
                    big(stats.wanted, "on the wantlist")
                    big(stats.addedLast30Days, "added in 30 days")
                }
                .padding(.vertical, 6)
                let milestone = stats.nextMilestone
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Next stop: **\(milestone.target.formatted())**")
                        Spacer()
                        Text("\(milestone.toGo) to go").foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.subheadline)
                    let step = stats.records < 100 ? 25 : 100
                    ProgressView(value: Double(step - milestone.toGo), total: Double(step))
                        .tint(Theme.accent)
                }
                if let value, !value.median.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Worth about **\(value.median)**").font(.subheadline)
                        Text("Discogs estimate · \(value.minimum) to \(value.maximum)").jCard()
                    }
                }
            }

            if !wants.isEmpty {
                Section("On your wantlist") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(wants) { want in
                                Button { openRelease = ReleaseRef(releaseId: want.releaseId) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        CoverImage(url: want.thumb.flatMap(URL.init(string:)), title: want.displayTitle, size: 96)
                                        Text(DisplayName.clean(want.title)).font(.caption.weight(.semibold)).lineLimit(1)
                                        Text(DisplayName.clean(want.artist)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .frame(width: 96, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
            }

            if !stats.formats.isEmpty {
                Section("Formats") {
                    let most = Double(stats.formats.map(\.count).max() ?? 1)
                    ForEach(stats.formats) { f in
                        NavigationLink {
                            RecordListView(title: f.name, items: CrateStats.items(items, matching: .format(f.name)))
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(f.name).font(.subheadline)
                                    Spacer()
                                    Text(f.count.formatted()).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                GeometryReader { geo in
                                    Capsule().fill(color(forFormat: f.name))
                                        .frame(width: max(6, geo.size.width * Double(f.count) / most))
                                }
                                .frame(height: 8)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }

            if !stats.decades.isEmpty {
                Section {
                    Chart(stats.decades) { d in
                        BarMark(x: .value("Decade", d.name), y: .value("Records", d.count))
                            .foregroundStyle(Theme.accent.gradient)
                    }
                    .chartYAxis(.hidden)
                    .frame(height: 160)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(stats.decades) { d in
                                NavigationLink {
                                    RecordListView(title: d.name,
                                                   items: CrateStats.items(items, matching: .decade(Int(d.name.dropLast()) ?? 0)))
                                } label: {
                                    Text("\(d.name) · \(d.count)").font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Theme.accent.opacity(0.15), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if let oldest = stats.oldest, let year = oldest.year {
                        Button { openRelease = ReleaseRef(releaseId: oldest.releaseId) } label: {
                            Text("Oldest: **\(oldest.displayTitle)** (\(String(year)))").font(.footnote)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("By decade")
                }
            }

            if stats.addedByMonth.contains(where: { $0.count > 0 }) {
                Section {
                    Chart(stats.addedByMonth) { m in
                        BarMark(x: .value("Month", monthLabel(m.name)), y: .value("Added", m.count))
                            .foregroundStyle(Theme.otherPressing.gradient)
                    }
                    .frame(height: 150)
                } header: {
                    Text("Added in the last year")
                }
            }

            ranking("Most-owned artists", stats.topArtists) { .artist($0) }
            ranking("Favourite styles", stats.topStyles) { .style($0) }
            ranking("Top labels", stats.topLabels) { .label($0) }

            if !stats.duplicates.isEmpty {
                Section {
                    ForEach(stats.duplicates.prefix(30)) { d in
                        Button { openRelease = ReleaseRef(releaseId: d.item.releaseId) } label: {
                            HStack(spacing: 12) {
                                CoverImage(url: d.item.thumb.flatMap(URL.init(string:)), title: d.item.displayTitle, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(DisplayName.clean(d.item.title)).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(DisplayName.clean(d.item.artist)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text("×\(d.copies)").font(.headline.monospacedDigit()).foregroundStyle(Theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Doubles")
                } footer: {
                    Text("\(stats.copies - stats.records) extra \(stats.copies - stats.records == 1 ? "copy" : "copies"): swap or sell fodder.")
                }
            }

            // The Easter egg: scroll all the way down and the record corner is waiting.
            Section {
                StereoView(items: items) { openRelease = ReleaseRef(releaseId: $0.releaseId) }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            } header: {
                Text("You found the record corner")
            }
        }
        .crateBackground()
        .navigationTitle("Your crate")
        .toolbar {
            if let shareImage {
                ShareLink(item: shareImage, preview: SharePreview("My crate", image: shareImage)) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
        .task {
            renderShareCard()
            guard settings.isConfigured, value == nil else { return }
            value = try? await settings.discogs().collectionValue(username: settings.username)
            renderShareCard()
        }
    }

    @MainActor private func renderShareCard() {
        let renderer = ImageRenderer(content: CrateShareCard(stats: stats, value: value))
        renderer.scale = 3
        if let ui = renderer.uiImage { shareImage = Image(uiImage: ui) }
    }

    private func big(_ value: Int, _ label: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted()).font(.largeTitle.bold()).foregroundStyle(Theme.accent)
            Text(label).jCard()
            if let detail { Text(detail).font(.caption2).foregroundStyle(.tertiary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func ranking(_ title: String, _ counts: [CrateStats.Count],
                                      filter: @escaping (String) -> CrateStats.Filter) -> some View {
        if !counts.isEmpty {
            Section(title) {
                ForEach(Array(counts.prefix(5).enumerated()), id: \.offset) { i, c in
                    NavigationLink {
                        RecordListView(title: c.name, items: CrateStats.items(items, matching: filter(c.name)))
                    } label: {
                        HStack {
                            Text("\(i + 1)").font(.headline.monospacedDigit()).foregroundStyle(Theme.accent).frame(width: 22)
                            Text(c.name).lineLimit(1)
                            Spacer()
                            Text(c.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    private func color(forFormat name: String) -> Color {
        switch name {
        case "Vinyl": return Theme.accent
        case "CD": return Theme.otherPressing
        case "Cassette": return Theme.wanted
        case "DVD": return Theme.owned
        default: return .gray
        }
    }

    /// "2026-03" → "Mar".
    private func monthLabel(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[1]), (1...12).contains(m) else { return key }
        return Calendar.current.shortMonthSymbols[m - 1]
    }
}

/// The records behind a tapped stats row.
struct RecordListView: View {
    let title: String
    let items: [DiscogsItem]
    @State private var openRelease: ReleaseRef?

    var body: some View {
        List(items) { item in
            Button { openRelease = ReleaseRef(releaseId: item.releaseId) } label: {
                HStack(spacing: 12) {
                    CoverImage(url: item.thumb.flatMap(URL.init(string:)), title: item.displayTitle, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DisplayName.clean(item.title)).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(DisplayName.clean(item.artist)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Text([CrateStats.format(of: item.formats), item.year.map(String.init)].compactMap { $0 }
                                .joined(separator: " · "))
                            .jCard()
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .crateBackground()
        .navigationTitle("\(title) · \(items.count)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
    }
}

/// A shareable picture of the headline numbers.
struct CrateShareCard: View {
    let stats: CrateStats
    let value: CollectionValue?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Christine's Crate").font(.system(size: 26, weight: .black, design: .rounded))
            HStack(spacing: 24) {
                number(stats.records, "records")
                number(stats.artists, "artists")
            }
            HStack(spacing: 8) {
                ForEach(stats.formats.prefix(4)) { f in
                    Text("\(f.name) \(f.count.formatted())").font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.white.opacity(0.15), in: Capsule())
                }
            }
            if let top = stats.topArtists.first {
                Text("Most owned: **\(top.name)** (\(top.count))").font(.subheadline)
            }
            if let style = stats.topStyles.first {
                Text("Favourite style: **\(style.name)**").font(.subheadline)
            }
            if let value, !value.median.isEmpty {
                Text("Worth about **\(value.median)**").font(.subheadline)
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(width: 360, alignment: .leading)
        .background(LinearGradient(colors: [Color(hex: 0xFF4FA3), Color(hex: 0x7B3FE4)], startPoint: .topLeading,
                                   endPoint: .bottomTrailing))
    }

    private func number(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value.formatted()).font(.system(size: 40, weight: .heavy, design: .rounded))
            Text(label.uppercased()).font(.caption.weight(.bold)).opacity(0.8)
        }
    }
}
