import SwiftUI
import Charts
import CatalogCore

struct CrateStatsView: View {
    let stats: CrateStats

    @Environment(LibraryStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var openRelease: ReleaseRef?
    @State private var value: CollectionValue?
    @State private var shareImage: Image?
    /// Whether her Discogs collection and wantlist are public (nil until checked or offline).
    @State private var shelfPublic: Bool?
    @State private var wantsPublic: Bool?
    @State private var privateNote = false
    @State private var drill: Drill?
    @State private var showFlow = false

    struct Drill: Hashable, Identifiable {
        let title: String
        /// Nil means her coloured vinyl.
        let filter: CrateStats.Filter?
        var id: Self { self }

        func items(_ all: [DiscogsItem]) -> [DiscogsItem] {
            guard let filter else {
                var seen = Set<Int>()
                return all.filter { $0.kind == .collection && $0.isColouredVinyl && seen.insert($0.releaseId).inserted }
            }
            return CrateStats.items(all, matching: filter)
        }
    }

    private var items: [DiscogsItem] { store.library.items }
    private var wants: [DiscogsItem] {
        var seen = Set<Int>()
        return items.filter { $0.kind == .wantlist && seen.insert($0.releaseId).inserted }
    }

    /// "My crate" with the Cover Flow button beside it.
    private var titleRow: some View {
        HStack(alignment: .center) {
            Text("My crate").font(.largeTitle.bold())
            Spacer()
            Button { showFlow = true } label: {
                CoverFlowGlyph()
                    .frame(width: 26, height: 16)
                    .frame(width: 46, height: 46)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cover Flow: flip through your crate")
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    }

    var body: some View {
        List {
            // The title sits in the list so Cover Flow can sit beside it, under the share button.
            Section { titleRow }
            ListeningSection()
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
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(wants) { want in
                                Button { openRelease = ReleaseRef(releaseId: want.releaseId) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        CoverImage(url: want.largeCover.flatMap(URL.init(string:)), title: want.displayTitle, size: 96)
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
                        // A value, not a built page: the list is only worked out when she taps.
                        NavigationLink(value: Drill(title: f.name, filter: .format(f.name))) {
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
                    // Her coloured pressings: splatter, marble, clear, "beer bottle"…
                    if stats.colouredCount > 0 {
                        NavigationLink(value: Drill(title: "Coloured vinyl", filter: nil)) {
                            HStack {
                                Label("Coloured vinyl", systemImage: "paintpalette").font(.subheadline)
                                Spacer()
                                Text(stats.colouredCount.formatted()).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if !stats.decades.isEmpty {
                Section {
                    Chart(stats.decades) { d in
                        BarMark(x: .value("Decade", d.name), y: .value("Records", d.count))
                            .foregroundStyle(Theme.accent.gradient)
                            .annotation(position: .top) {
                                Text("\(d.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                    }
                    .chartYAxis(.hidden)
                    .frame(height: 170)
                    .tapToOpen { (name: String) in
                        drill = Drill(title: name, filter: .decade(Int(name.dropLast()) ?? 0))
                    }
                    if let oldest = stats.oldest, let year = oldest.year {
                        Button { openRelease = ReleaseRef(releaseId: oldest.releaseId) } label: {
                            Text("Oldest: **\(oldest.displayTitle)** (\(String(year)))").font(.footnote)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("By decade")
                } footer: {
                    Text("Tap a bar to see those records.")
                }
            }

            if stats.addedByMonth.contains(where: { $0.count > 0 }) {
                Section {
                    Chart(stats.addedByMonth) { m in
                        BarMark(x: .value("Month", monthLabel(m.name)), y: .value("Added", m.count))
                            .foregroundStyle(Theme.otherPressing.gradient)
                    }
                    .frame(height: 150)
                    .tapToOpen { (label: String) in
                        if let month = stats.addedByMonth.last(where: { monthLabel($0.name) == label }), month.count > 0 {
                            drill = Drill(title: "Added in \(label)", filter: .added(month.name))
                        }
                    }
                } header: {
                    Text("Added in the last year")
                }
            }

            ranking("Most-owned artists", stats.topArtists) { .artist($0) }
            ranking("Favourite styles", stats.topStyles) { .style($0) }
            ranking("Top labels", stats.topLabels) { .label($0) }

            if !stats.duplicates.isEmpty {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(stats.duplicates) { d in
                                Button { openRelease = ReleaseRef(releaseId: d.item.releaseId) } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        CoverImage(url: d.item.largeCover.flatMap(URL.init(string:)), title: d.item.displayTitle, size: 96)
                                            .overlay(alignment: .topTrailing) {
                                                Text("×\(d.copies)").font(.caption.weight(.heavy))
                                                    .foregroundStyle(.white)
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(Theme.accent, in: Capsule())
                                                    .padding(4)
                                            }
                                        Text(DisplayName.clean(d.item.title)).font(.caption.weight(.semibold)).lineLimit(1)
                                        Text(DisplayName.clean(d.item.artist)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .frame(width: 96, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                } header: {
                    Text("Doubles · \(stats.duplicates.count)")
                } footer: {
                    Text("\(stats.copies - stats.records) extra \(stats.copies - stats.records == 1 ? "copy" : "copies"): swap or sell fodder.")
                }
            }

            AppAddedSection()

            // The Easter egg. On iOS 18 it's hidden: pull past the bottom and hold.
            // Older systems can't read the over-scroll, so they keep the plain section.
            if #available(iOS 18, *) {
                // Revealed by .hiddenRecordCorner below.
            } else {
                Section {
                    StereoView(items: items) { openRelease = ReleaseRef(releaseId: $0.releaseId) }
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                } header: {
                    Text("You found the record corner")
                }
            }
        }
        .crateBackground()
        .hiddenRecordCorner(items: items)
        .navigationTitle("My crate")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showFlow) { CoverFlowView(items: items) }
        .toolbar {
            // The big title is in the list (beside Cover Flow), so the bar shows none.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
            ToolbarItem(placement: .topBarTrailing) { shareMenu }
        }
        .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
        .navigationDestination(for: Drill.self) { d in RecordListView(title: d.title, items: d.items(items), discs: d.filter == nil) }
        .navigationDestination(item: $drill) { d in RecordListView(title: d.title, items: d.items(items), discs: d.filter == nil) }
        .task {
            // Draw the share card once, after the page is up and the value is in (or isn't coming).
            if settings.isConfigured, value == nil {
                value = try? await settings.discogs().collectionValue(username: settings.username)
            }
            if shareImage == nil || value != nil { renderShareCard() }
        }
    }

    /// Her crate card, links friends can open (no token in them), and the web crate on another device.
    private var shareMenu: some View {
        Menu {
            if let shareImage {
                ShareLink(item: shareImage, preview: SharePreview("My crate", image: shareImage)) {
                    Label("Share my crate card", systemImage: "photo")
                }
            }
            if let shelf = WebCrate.shelf(settings.username) {
                if shelfPublic == false {
                    // A link to an empty page is worse than no link: say why, and how to fix it.
                    Button { privateNote = true } label: { Label("Share my shelf", systemImage: "square.stack.3d.up") }
                } else {
                    ShareLink(item: shelf, subject: Text("My record collection"),
                              message: Text("Have a dig through my records")) {
                        Label("Share my shelf", systemImage: "square.stack.3d.up")
                    }
                }
            }
            if !wants.isEmpty {
                ShareLink(item: WebCrate.giftList(wants, username: settings.username, linkToCovers: wantsPublic != false),
                          subject: Text("Records I'm after")) {
                    Label("Share my wantlist for gifts", systemImage: "gift")
                }
            }
            if let open = WebCrate.open(token: settings.discogsToken) {
                Link(destination: open) { Label("Open in the web crate", systemImage: "safari") }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel("Share")
        .task(id: settings.username) {
            guard !settings.username.isEmpty else { return }
            shelfPublic = await WebCrate.isPublic(settings.username, wantlist: false)
            wantsPublic = await WebCrate.isPublic(settings.username, wantlist: true)
        }
        .alert("Your collection is private", isPresented: $privateNote) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Friends would see an empty page. To share it, go to discogs.com → Settings → Privacy and make your collection public. The crate card shares without it.")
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
            if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func ranking(_ title: String, _ counts: [CrateStats.Count],
                                      filter: @escaping (String) -> CrateStats.Filter) -> some View {
        if !counts.isEmpty {
            Section(title) {
                ForEach(Array(counts.prefix(5).enumerated()), id: \.offset) { i, c in
                    NavigationLink(value: Drill(title: c.name, filter: filter(c.name))) {
                        HStack(spacing: 10) {
                            Text("\(i + 1)").font(.headline.monospacedDigit()).foregroundStyle(Theme.accent).frame(width: 22)
                            CoverFan(items: stats.examples[filter(c.name)] ?? [])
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

/// The records behind a tapped stats row: a collage header with the numbers, then a wall of covers.
struct RecordListView: View {
    let title: String
    let items: [DiscogsItem]
    /// Coloured vinyl: each record peeks out of its sleeve in its own colour, like Cover Flow.
    var discs = false
    @State private var openRelease: ReleaseRef?
    /// The tile whose record is slid right out (first tap); a second tap opens it.
    @State private var revealed: Int?

    private var years: String? {
        let ys = items.compactMap(\.year).filter { $0 > 1800 }
        guard let lo = ys.min(), let hi = ys.max() else { return nil }
        return lo == hi ? String(lo) : "\(lo)–\(hi)"
    }
    private var formats: [CrateStats.Count] { CrateStats.ranked(items.map { CrateStats.format(of: $0.formats) }) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: discs ? 108 : 100), spacing: 12)], spacing: 16) {
                    ForEach(items) { item in
                        Button {
                                if discs && revealed != item.releaseId {
                                    withAnimation(.spring(duration: 0.45)) { revealed = item.releaseId }
                                } else {
                                    openRelease = ReleaseRef(releaseId: item.releaseId)
                                }
                            } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                if discs {
                                    PeekingSleeve(item: item, revealed: revealed == item.releaseId)
                                } else {
                                    CoverImage(url: item.largeCover.flatMap(URL.init(string:)), title: item.displayTitle, size: 104, cornerRadius: 8)
                                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                                }
                                Text(DisplayName.clean(item.title)).font(.caption.weight(.semibold)).lineLimit(2)
                                Text([discs ? (VinylColour.name(of: item.formats) ?? "Vinyl") : CrateStats.format(of: item.formats),
                                       item.year.map(String.init)].compactMap { $0 }
                                        .joined(separator: " · "))
                                    .lineLimit(discs ? 2 : 1)
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(width: discs ? 110 : 104, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .crateBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.bold()).lineLimit(2).minimumScaleFactor(0.6)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(items.count.formatted()).font(.title.bold()).foregroundStyle(Theme.accent)
                Text(items.count == 1 ? "record" : "records").font(.headline).foregroundStyle(.secondary)
                if let years { Text("· \(years)").font(.headline).foregroundStyle(.secondary) }
            }
            HStack(spacing: 6) {
                ForEach(formats) { f in
                    Text("\(f.name) \(f.count)").font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.15), in: Capsule())
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .bottomLeading)
        .background {
            ZStack(alignment: .topTrailing) {
                // A tilted collage of their covers behind the numbers.
                HStack(spacing: -28) {
                    ForEach(Array(items.prefix(6).enumerated()), id: \.offset) { i, item in
                        CoverImage(url: item.largeCover.flatMap(URL.init(string:)), title: item.displayTitle, size: 110, cornerRadius: 8)
                            .rotationEffect(.degrees(Double((i * 7) % 5) * 3 - 6))
                            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                    }
                }
                .fixedSize()
                .padding(.top, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                LinearGradient(colors: [Theme.card, Theme.card.opacity(0.85), .clear], startPoint: .bottom, endPoint: .top)
            }
            .background(Theme.card)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }
}

/// Three covers fanned out, for a ranking row.
struct CoverFan: View {
    let items: [DiscogsItem]
    var body: some View {
        ZStack {
            ForEach(Array(items.enumerated().reversed()), id: \.offset) { i, item in
                CoverImage(url: item.thumb.flatMap(URL.init(string:)), title: item.displayTitle, size: 30, cornerRadius: 4)
                    .rotationEffect(.degrees(Double(i) * 8 - 8))
                    .offset(x: CGFloat(i) * 9)
                    .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
            }
        }
        .frame(width: 52, height: 34, alignment: .leading)
    }
}

extension View {
    /// Tap a bar of a chart with a text x-axis to get that bar's label.
    func tapToOpen(_ open: @escaping (String) -> Void) -> some View {
        chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let frame = proxy.plotFrame else { return }
                        let x = location.x - geo[frame].origin.x
                        if let label: String = proxy.value(atX: x) { open(label) }
                    }
            }
        }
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

/// Links to the web crate (GitHub Pages). Links for friends carry only her Discogs username;
/// the link to open it herself carries her token after "#", which browsers never send to a server.
enum WebCrate {
    static let base = "https://markislav.github.io/discogs-cataloguer/"

    static func shelf(_ username: String) -> URL? {
        guard !username.isEmpty, let u = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "\(base)#/u/\(u)")
    }

    static func open(token: String) -> URL? {
        let t = token.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let enc = t.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "\(base)#t=\(enc)")
    }

    /// A plain-text gift list: the exact pressing of each want (format, colour, label and number),
    /// so nobody buys the wrong one. Ends with the link to the list with covers.
    static func giftList(_ wants: [DiscogsItem], username: String, linkToCovers: Bool = true) -> String {
        let lines = wants.sorted { ($0.displayArtist.lowercased(), $0.title) < ($1.displayArtist.lowercased(), $1.title) }
            .map { w -> String in
                let pressing = [pressingWords(w.formats),
                                w.year.map(String.init),
                                [w.labels.first.map(DisplayName.clean), w.catnos.first].compactMap { $0 }.joined(separator: " ")]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                return "• \(w.displayArtist) – \(DisplayName.clean(w.title))\n  \(pressing)"
            }
        var text = "Records I'm after (the exact pressing matters, it's on the second line):\n\n" + lines.joined(separator: "\n")
        if linkToCovers, let shelf = shelf(username) { text += "\n\nWith covers: \(shelf.absoluteString)/gifts" }
        return text
    }

    /// Just what tells pressings apart: "Vinyl, 7\", Red Translucent". The rest of Discogs' format
    /// words (Reissue, Remastered, Heavyweight, Gatefold…) made the gift list hard to read.
    static func pressingWords(_ formats: [String]) -> String {
        let medium = CrateStats.format(of: formats)
        var words = [medium == "Other" ? (formats.first ?? "") : medium]
        if let size = formats.first(where: { ["7\"", "10\"", "12\""].contains($0) }) { words.append(size) }
        if formats.contains("Box Set") { words.append("Box Set") }
        if medium == "Vinyl", VinylColour.isColoured(formats), let colour = VinylColour.name(of: formats) { words.append(colour) }
        return words.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Whether anyone (no token) can see her collection or wantlist on Discogs: the shared web
    /// pages are empty otherwise. nil when Discogs couldn't be reached.
    static func isPublic(_ username: String, wantlist: Bool) async -> Bool? {
        guard let u = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.discogs.com/users/\(u)/" + (wantlist ? "wants" : "collection/folders/0/releases") + "?per_page=1")
        else { return nil }
        var req = URLRequest(url: url)
        req.setValue("ChristinesCrate/1.0", forHTTPHeaderField: "User-Agent")
        guard let (_, response) = try? await URLSession.shared.data(for: req),
              let code = (response as? HTTPURLResponse)?.statusCode else { return nil }
        if code == 200 { return true }
        return [401, 403, 404].contains(code) ? false : nil
    }
}


/// A sleeve with its coloured record slid part way out to the right. The record slides out once
/// when the tile first appears (not with Reduce Motion).
private struct PeekingSleeve: View {
    let item: DiscogsItem
    /// Tapped: the record slides most of the way out.
    var revealed = false
    @State private var out = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let sleeve: CGFloat = 72

    var body: some View {
        ZStack(alignment: .leading) {
            VinylDisc(record: FlowRecord(item: item, copies: 1), size: sleeve * 0.94, sharp: false)
                .offset(x: revealed ? sleeve * 0.5 : out || reduceMotion ? sleeve * 0.22 : 0)
                .rotationEffect(.degrees(revealed && !reduceMotion ? 25 : 0))
                .padding(.leading, sleeve * 0.03)
            CoverImage(url: item.largeCover.flatMap(URL.init(string:)), title: item.displayTitle, size: sleeve, cornerRadius: 4)
                .shadow(color: .black.opacity(0.25), radius: 3, x: 2)
        }
        .frame(width: 110, height: sleeve, alignment: .leading)
        .onAppear {
            guard !out, !reduceMotion else { return }
            withAnimation(.spring(duration: 0.6).delay(0.1)) { out = true }
        }
        .accessibilityHidden(true)
    }
}
