import SwiftUI
import CatalogCore

/// Flip through her collection one cover at a time. The middle cover faces her and the others tilt
/// away; each format looks like itself: LP and 7" sleeves whose record slides out (in its own colour
/// for coloured vinyl), CD jewel cases with a silver disc, cassettes in clear cases, DVD cases.
/// Tap the middle cover to turn it over; tap again for its details.
struct CoverFlowView: View {
    let items: [DiscogsItem]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var shelf: Shelf = .all
    @State private var centre: Int?
    @State private var settled = false
    @State private var flipped = false
    @State private var openRelease: ReleaseRef?

    /// Width of one place on the shelf; every format fits inside it, standing on the same line.
    static let slot: CGFloat = 210
    static let height: CGFloat = 250

    enum Shelf: String, CaseIterable, Identifiable {
        case all = "All", vinyl = "Vinyl", cd = "CD", tape = "Tape", dvd = "DVD"
        var id: Self { self }
        func holds(_ m: Medium) -> Bool {
            switch self {
            case .all: true
            case .vinyl: m == .lp || m == .single
            case .cd: m == .cd
            case .tape: m == .cassette
            case .dvd: m == .dvd
            }
        }
    }

    /// One record per release, with how many copies she has, A to Z by artist.
    private var records: [FlowRecord] {
        var copies: [Int: Int] = [:]
        var first: [Int: DiscogsItem] = [:]
        for item in items where item.kind == .collection {
            copies[item.releaseId, default: 0] += 1
            if first[item.releaseId] == nil { first[item.releaseId] = item }
        }
        return first.values
            .map { FlowRecord(item: $0, copies: copies[$0.releaseId] ?? 1) }
            .sorted { ($0.sortKey, $0.item.title) < ($1.sortKey, $1.item.title) }
    }

    var body: some View {
        let all = records
        let shelves = Shelf.allCases.filter { s in s == .all || all.contains { s.holds($0.medium) } }
        let shown = all.filter { shelf.holds($0.medium) }
        let current = shown.first { $0.id == centre }

        NavigationStack {
            VStack(spacing: 0) {
                if shelves.count > 2 {
                    Picker("Format", selection: $shelf) {
                        ForEach(shelves) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.top, 8)
                }
                Spacer(minLength: 12)
                flow(shown)
                Spacer(minLength: 12)
                caption(current)
                    .frame(height: 110, alignment: .top)
                    .padding(.horizontal, 24)
                Spacer(minLength: 8)
            }
            .crateBackground()
            .navigationTitle("Cover Flow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
        }
        .sensoryFeedback(.selection, trigger: centre)
        .onChange(of: shelf) { _, _ in startPosition(in: all.filter { shelf.holds($0.medium) }) }
        .onAppear { startPosition(in: shown) }
    }

    /// Start at the record she added most recently.
    private func startPosition(in shown: [FlowRecord]) {
        flipped = false
        centre = shown.max { ($0.item.added ?? "") < ($1.item.added ?? "") }?.id ?? shown.first?.id
        settle()
    }

    private func settle() {
        settled = false
        let id = centre
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard centre == id else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.25)) { settled = true }
        }
    }

    @ViewBuilder private func flow(_ shown: [FlowRecord]) -> some View {
        let index = Dictionary(uniqueKeysWithValues: shown.enumerated().map { ($1.id, $0) })
        let centreIndex = centre.flatMap { index[$0] } ?? 0
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: reduceMotion ? 16 : -Self.slot * 0.42) {
                    ForEach(shown) { record in
                        let i = index[record.id] ?? 0
                        let isCentre = record.id == centre
                        FlowCard(record: record, isCentre: isCentre, settled: settled && isCentre && !reduceMotion,
                                 flipped: flipped && isCentre,
                                 sharp: abs(i - centreIndex) <= 2,
                                 onDetails: { openRelease = ReleaseRef(releaseId: record.id) })
                            .frame(width: Self.slot, height: Self.height, alignment: .bottom)
                            .visualEffect { [reduceMotion] content, proxy in
                                let width = proxy.bounds(of: .scrollView)?.width ?? 0
                                let mid = proxy.frame(in: .scrollView).midX
                                let t = max(-1, min(1, (mid - width / 2) / CoverFlowView.slot))
                                return content
                                    .rotation3DEffect(.degrees(reduceMotion ? 0 : -t * 58), axis: (x: 0, y: 1, z: 0),
                                                      perspective: 0.45)
                                    .scaleEffect(reduceMotion ? 1 : 1 - abs(t) * 0.12, anchor: .bottom)
                            }
                            .zIndex(Double(-abs(i - centreIndex)))
                            .onTapGesture {
                                if isCentre {
                                    withAnimation(.spring(duration: 0.5)) { flipped.toggle() }
                                } else {
                                    withAnimation(.snappy) { centre = record.id }
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(record.item.displayTitle)
                            .accessibilityHint(isCentre ? "Double-tap to turn it over" : "Double-tap to bring it to the front")
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $centre, anchor: .center)
            .safeAreaPadding(.horizontal, max(0, (geo.size.width - Self.slot) / 2))
            .onChange(of: centre) { _, _ in
                flipped = false
                settle()
            }
        }
        .frame(height: Self.height + 40)
    }

    @ViewBuilder private func caption(_ record: FlowRecord?) -> some View {
        if let record {
            Button { openRelease = ReleaseRef(releaseId: record.id) } label: {
                VStack(spacing: 4) {
                    Text(record.item.title).font(.title3.bold()).lineLimit(2)
                    Text(record.item.displayArtist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Text(record.line).jCard().padding(.top, 2)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .id(record.id)
            .transition(.opacity)
        }
    }
}

// MARK: - Records and formats

enum Medium { case lp, single, cd, cassette, dvd, other }

struct FlowRecord: Identifiable {
    let item: DiscogsItem
    let copies: Int
    var id: Int { item.releaseId }

    var medium: Medium {
        let f = Set(item.formats.flatMap { $0.components(separatedBy: ", ") }.map { $0.lowercased() })
        if f.contains("cassette") { return .cassette }
        if f.contains("cd") || f.contains("cdr") || f.contains("sacd") { return .cd }
        if f.contains("dvd") || f.contains("blu-ray") || f.contains("dvdr") { return .dvd }
        if f.contains("vinyl") || f.contains("lp") {
            return f.contains("7\"") || f.contains("10\"") && !f.contains("lp") ? .single : .lp
        }
        return .other
    }

    /// Discogs' colour text when it's coloured vinyl ("Red Translucent"), else nil.
    var colourName: String? {
        let parts = item.formats.flatMap { $0.components(separatedBy: ", ") }
        return VinylColour.isColoured(parts) ? VinylColour.name(of: parts) : nil
    }

    /// Artist without a leading "The", for A to Z.
    var sortKey: String {
        let a = item.displayArtist.lowercased()
        return a.hasPrefix("the ") ? String(a.dropFirst(4)) : a
    }

    /// "VINYL · 1985 · RED TRANSLUCENT · 2 COPIES"
    var line: String {
        let format: String = switch medium {
        case .lp: "Vinyl"
        case .single: "7\" single"
        case .cd: "CD"
        case .cassette: "Cassette"
        case .dvd: "DVD"
        case .other: item.primaryFormat
        }
        return [format, item.year.map(String.init), colourName, copies > 1 ? "\(copies) copies" : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - One card on the shelf

private struct FlowCard: View {
    let record: FlowRecord
    let isCentre: Bool
    /// The middle card has come to rest: its record or tape slides out.
    let settled: Bool
    let flipped: Bool
    /// Near the middle: worth the full-size cover.
    let sharp: Bool
    let onDetails: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            // A soft shadow on the floor.
            Ellipse().fill(.black.opacity(0.18)).frame(width: size.width * 0.9, height: 10).blur(radius: 6).offset(y: 4)
            ZStack {
                front.opacity(flipped ? 0 : 1)
                FlowBack(record: record, onDetails: onDetails)
                    .frame(width: max(size.width, 180), height: max(size.height, 180))
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                    .opacity(flipped ? 1 : 0)
            }
            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        }
    }

    private var size: CGSize {
        switch record.medium {
        case .lp, .other: CGSize(width: 200, height: 200)
        case .single: CGSize(width: 140, height: 140)
        case .cd: CGSize(width: 180, height: 160)
        case .cassette: CGSize(width: 116, height: 180)
        case .dvd: CGSize(width: 136, height: 192)
        }
    }

    @ViewBuilder private var front: some View {
        switch record.medium {
        case .lp, .single, .other:
            ZStack {
                VinylDisc(record: record, size: size.width * 0.96, sharp: sharp)
                    .offset(x: settled ? size.width * 0.42 : 0)
                Cover(record: record, sharp: sharp)
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.25)).frame(height: 1.5) }
                    .overlay(Rectangle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            }
        case .cd:
            ZStack {
                CompactDisc(size: size.height * 0.92)
                    .offset(x: settled ? size.width * 0.38 : 0)
                JewelCase(record: record, size: size, sharp: sharp)
            }
        case .cassette:
            ZStack {
                CassetteShell(record: record, width: size.width * 0.96)
                    .offset(y: settled ? -size.height * 0.42 : -size.height * 0.1)
                CassetteCase(record: record, size: size, sharp: sharp)
            }
        case .dvd:
            DVDCase(record: record, size: size, sharp: sharp)
        }
    }
}

/// The cover: the small thumbnail at once, the full-size one laid over it near the middle.
private struct Cover: View {
    let record: FlowRecord
    let sharp: Bool
    var body: some View {
        GeometryReader { geo in
            let side = max(geo.size.width, geo.size.height)
            ZStack {
                CoverImage(url: record.item.thumb.flatMap(URL.init(string:)), title: record.item.displayTitle,
                           size: side, cornerRadius: 0)
                if sharp, let large = record.item.cover.flatMap(URL.init(string:)) {
                    SharpImage(url: large).frame(width: side, height: side)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }
}

/// Shows an image only once it's loaded, so nothing flashes over the thumbnail beneath it.
private struct SharpImage: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        ZStack { if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } }
            .task(id: url) {
                let loaded = await CoverCache.shared.image(for: url)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

// MARK: - Formats

private struct VinylDisc: View {
    let record: FlowRecord
    let size: CGFloat
    let sharp: Bool

    var body: some View {
        let name = record.colourName?.lowercased() ?? ""
        let picture = name.contains("picture")
        let clear = ["clear", "transparent", "crystal", "translucent"].contains { name.contains($0) }
        let colour = record.colourName.flatMap(ReleaseSheet.swatch) ?? Color(white: 0.07)
        ZStack {
            if picture {
                Cover(record: record, sharp: sharp).frame(width: size, height: size).clipShape(Circle())
            } else {
                Circle().fill(colour.opacity(clear ? 0.45 : 1))
                if name.contains("splatter") || name.contains("marble") || name.contains("swirl") {
                    Circle().fill(AngularGradient(colors: [.white.opacity(0.35), .clear, .black.opacity(0.25), .clear,
                                                           .white.opacity(0.3), .clear], center: .center))
                }
                // Grooves.
                ForEach(0..<7, id: \.self) { g in
                    Circle().strokeBorder(.white.opacity(clear ? 0.12 : 0.06), lineWidth: 0.6)
                        .padding(size * (0.04 + CGFloat(g) * 0.04))
                }
                // Label.
                Circle().fill(Theme.accent.opacity(0.85)).frame(width: size * 0.32)
            }
            Circle().fill(Color("LaunchBackground")).frame(width: size * 0.035)
            // A sheen across the shine.
            Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.18), .clear, .clear, .white.opacity(0.12), .clear],
                                          center: .center))
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.3), radius: 3, x: 1)
    }
}

private struct CompactDisc: View {
    let size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(AngularGradient(colors: [Color(white: 0.85), .pink.opacity(0.5), .cyan.opacity(0.5),
                                                   .yellow.opacity(0.45), Color(white: 0.9), .purple.opacity(0.35),
                                                   Color(white: 0.85)], center: .center))
            Circle().strokeBorder(.white.opacity(0.6), lineWidth: 1)
            Circle().fill(Color(white: 0.92)).frame(width: size * 0.3)
            Circle().strokeBorder(.black.opacity(0.15), lineWidth: 0.5).frame(width: size * 0.3)
            Circle().fill(Color("LaunchBackground")).frame(width: size * 0.1)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.2), radius: 2)
    }
}

private struct JewelCase: View {
    let record: FlowRecord
    let size: CGSize
    let sharp: Bool
    var body: some View {
        let hinge: CGFloat = 9
        HStack(spacing: 0) {
            // The hinge down the left.
            LinearGradient(colors: [Color(white: 0.25), Color(white: 0.45), Color(white: 0.3)], startPoint: .leading, endPoint: .trailing)
                .frame(width: hinge)
            Cover(record: record, sharp: sharp).padding(3)
        }
        .frame(width: size.width, height: size.height)
        .background(Color(white: 0.85).opacity(0.5))
        // The plastic catching the light.
        .overlay(LinearGradient(colors: [.white.opacity(0.35), .clear, .clear, .white.opacity(0.12)],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.5), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

private struct CassetteCase: View {
    let record: FlowRecord
    let size: CGSize
    let sharp: Bool
    var body: some View {
        Cover(record: record, sharp: sharp)
            .padding(4)
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.9).opacity(0.45))
            .overlay(LinearGradient(colors: [.white.opacity(0.4), .clear, .white.opacity(0.1)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.6), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

private struct CassetteShell: View {
    let record: FlowRecord
    let width: CGFloat
    var body: some View {
        let h = width * 0.63
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.16))
            VStack(spacing: h * 0.06) {
                // Paper label with the title.
                Text(record.item.title).font(.system(size: max(6, width * 0.07), weight: .semibold))
                    .lineLimit(1).foregroundStyle(.black.opacity(0.75))
                    .padding(.horizontal, 6)
                    .frame(width: width * 0.86, height: h * 0.2)
                    .background(Color(hex: 0xF3ECE2), in: RoundedRectangle(cornerRadius: 2))
                // The window with two reels.
                HStack(spacing: width * 0.18) { reel; reel }
                    .padding(.horizontal, width * 0.08)
                    .frame(height: h * 0.34)
                    .background(Color(white: 0.3), in: Capsule())
            }
        }
        .frame(width: width, height: h)
        .shadow(color: .black.opacity(0.3), radius: 2)
    }
    private var reel: some View {
        ZStack {
            Circle().fill(Color(hex: 0x3FE0E8).opacity(0.9))
            Circle().fill(Color(white: 0.16)).padding(width * 0.03)
            Circle().fill(.white.opacity(0.85)).frame(width: width * 0.05)
        }
        .frame(width: width * 0.16, height: width * 0.16)
    }
}

private struct DVDCase: View {
    let record: FlowRecord
    let size: CGSize
    let sharp: Bool
    var body: some View {
        Cover(record: record, sharp: sharp)
            .padding(.horizontal, 5).padding(.vertical, 6)
            .frame(width: size.width, height: size.height)
            .background(Color(white: 0.1))
            .overlay(LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .topLeading, endPoint: .center))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }
}

/// The back of a turned-over card: what's on the sleeve's back that she'd look for.
private struct FlowBack: View {
    let record: FlowRecord
    let onDetails: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(record.item.title).font(.subheadline.bold()).lineLimit(2)
            Text(record.item.displayArtist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Divider().padding(.vertical, 2)
            ForEach(facts, id: \.self) { Text($0).font(.caption2).lineLimit(1) }
            Spacer(minLength: 0)
            Button("Details", action: onDetails).font(.caption.bold()).foregroundStyle(Theme.accent)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.08)))
        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
    }
    /// "Island Records · IS 422", or just the label.
    private func labelLine(_ i: DiscogsItem) -> String? {
        guard let label = i.labels.first else { return nil }
        if let catno = i.catnos.first { return "\(label) · \(catno)" }
        return label
    }

    private var facts: [String] {
        let i = record.item
        return [
            i.year.map { "Released \($0)" },
            labelLine(i),
            record.colourName.map { "Colour: \($0)" },
            record.copies > 1 ? "You have \(record.copies) copies" : "In your collection",
        ].compactMap { $0 }
    }
}

// MARK: - The button's icon

/// Three covers: one facing forward, two tilted away either side.
struct CoverFlowGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let side = h
            let mid = CGRect(x: (w - side) / 2, y: 0, width: side, height: side)
            let wing = (w - side) / 2 + side * 0.18
            func trapezoid(outerX: CGFloat, innerX: CGFloat) -> Path {
                var p = Path()
                let inset = h * 0.16
                p.move(to: CGPoint(x: outerX, y: inset))
                p.addLine(to: CGPoint(x: innerX, y: 0))
                p.addLine(to: CGPoint(x: innerX, y: h))
                p.addLine(to: CGPoint(x: outerX, y: h - inset))
                p.closeSubpath()
                return p
            }
            ctx.fill(trapezoid(outerX: 0, innerX: wing), with: .color(Theme.accent.opacity(0.45)))
            ctx.fill(trapezoid(outerX: w, innerX: w - wing), with: .color(Theme.accent.opacity(0.45)))
            ctx.fill(Path(roundedRect: mid, cornerRadius: h * 0.12), with: .color(Theme.accent))
            ctx.stroke(Path(roundedRect: mid, cornerRadius: h * 0.12), with: .color(.white.opacity(0.6)), lineWidth: 1)
        }
    }
}
