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
                Tile(value: stats.addedThisYear, label: "added this year")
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

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    big(stats.records, "records", detail: stats.copies > stats.records ? "\(stats.copies) copies" : nil)
                    big(stats.artists, "artists")
                    big(stats.wanted, "on the wantlist")
                    big(stats.addedThisYear, "added this year")
                }
                .padding(.vertical, 6)
            }

            if !stats.formats.isEmpty {
                Section("Formats") {
                    let most = Double(stats.formats.map(\.count).max() ?? 1)
                    ForEach(stats.formats) { f in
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

            if !stats.decades.isEmpty {
                Section("By decade") {
                    Chart(stats.decades) { d in
                        BarMark(x: .value("Decade", d.name), y: .value("Records", d.count))
                            .foregroundStyle(Theme.accent.gradient)
                    }
                    .chartYAxis(.hidden)
                    .frame(height: 160)
                    if let oldest = stats.oldest, let year = oldest.year {
                        Text("Oldest: **\(oldest.displayTitle)** (\(String(year)))")
                            .font(.footnote)
                    }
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

            ranking("Most-owned artists", stats.topArtists)
            ranking("Favourite styles", stats.topStyles)
            ranking("Top labels", stats.topLabels)
        }
        .crateBackground()
        .navigationTitle("Your crate")
    }

    private func big(_ value: Int, _ label: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted()).font(.largeTitle.bold()).foregroundStyle(Theme.accent)
            Text(label).jCard()
            if let detail { Text(detail).font(.caption2).foregroundStyle(.tertiary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func ranking(_ title: String, _ counts: [CrateStats.Count]) -> some View {
        if !counts.isEmpty {
            Section(title) {
                ForEach(Array(counts.prefix(5).enumerated()), id: \.offset) { i, c in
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
