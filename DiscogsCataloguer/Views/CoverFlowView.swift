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

    // Worked out once (and when the tab changes), never while she's swiping: 1,000+ records.
    @State private var all: [FlowRecord] = []
    @State private var shelves: [Shelf] = []
    @State private var shown: [FlowRecord] = []
    @State private var position: [Int: Int] = [:]
    @State private var letters: [String] = []
    @State private var firstByLetter: [String: Int] = [:]
    @State private var newest: Int?

    @State private var shelf: Shelf = .all
    @State private var centre: Int?
    @State private var settled = false
    @State private var flipped = false
    @State private var openRelease: ReleaseRef?

    /// Width of one place on the shelf; every format fits inside it, standing on the same line.
    static let slot: CGFloat = 250
    static let height: CGFloat = 300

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

    var body: some View {
        let current = centre.flatMap { position[$0] }.map { shown[$0] }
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
                Spacer(minLength: 8).frame(maxHeight: 28)
                flow
                caption(current)
                    .frame(height: 120, alignment: .top)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
                if letters.count > 3 {
                    AZScrubber(letters: letters) { jump(to: $0) }
                        .padding(.horizontal, 12)
                }
                Spacer(minLength: 8)
            }
            .crateBackground()
            .navigationTitle("Cover Flow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
        }
        .sensoryFeedback(.selection, trigger: centre)
        .onChange(of: shelf) { _, _ in fill(startAt: nil) }
        .task { load() }
    }

    /// One record per release, with how many copies she has, A to Z by artist.
    private func load() {
        guard all.isEmpty else { return }
        var copies: [Int: Int] = [:]
        var first: [Int: DiscogsItem] = [:]
        for item in items where item.kind == .collection {
            copies[item.releaseId, default: 0] += 1
            if first[item.releaseId] == nil { first[item.releaseId] = item }
        }
        all = first.values
            .map { FlowRecord(item: $0, copies: copies[$0.releaseId] ?? 1) }
            .sorted { ($0.sortKey, $0.item.title) < ($1.sortKey, $1.item.title) }
        shelves = Shelf.allCases.filter { s in s == .all || all.contains { s.holds($0.medium) } }
        newest = all.max { ($0.item.added ?? "") < ($1.item.added ?? "") }?.id
        fill(startAt: newest)
    }

    /// The records on this tab, the A to Z letters they start with, and where to start.
    private func fill(startAt id: Int?) {
        shown = all.filter { shelf.holds($0.medium) }
        position = Dictionary(uniqueKeysWithValues: shown.enumerated().map { ($1.id, $0) })
        var firsts: [String: Int] = [:]
        var order: [String] = []
        for r in shown where firsts[r.letter] == nil { firsts[r.letter] = r.id; order.append(r.letter) }
        firstByLetter = firsts
        letters = order
        flipped = false
        // Opens on her latest addition when it's on this tab, else the newest on the tab.
        centre = id.flatMap { position[$0] != nil ? $0 : nil }
            ?? shown.max { ($0.item.added ?? "") < ($1.item.added ?? "") }?.id
        settle()
    }

    private func jump(to letter: String) {
        guard let id = firstByLetter[letter], id != centre else { return }
        flipped = false
        centre = id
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

    private var flow: some View {
        let centreIndex = centre.flatMap { position[$0] } ?? 0
        return GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: reduceMotion ? 16 : -Self.slot * 0.42) {
                    ForEach(shown) { record in
                        let distance = abs((position[record.id] ?? 0) - centreIndex)
                        let isCentre = record.id == centre
                        FlowCard(record: record, isCentre: isCentre, settled: settled && isCentre && !reduceMotion,
                                 flipped: flipped && isCentre,
                                 sharp: distance <= 2,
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
                            // The middle card (and its record sliding out) sits over its neighbours.
                            .zIndex(isCentre ? 1000 : Double(-distance))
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
        .frame(height: Self.height + 30)
    }

    @ViewBuilder private func caption(_ record: FlowRecord?) -> some View {
        if let record {
            Button { openRelease = ReleaseRef(releaseId: record.id) } label: {
                VStack(spacing: 4) {
                    if record.id == newest {
                        Text("Your latest addition").font(.caption.bold()).foregroundStyle(Theme.accent)
                    }
                    Text(record.item.title).font(.title3.bold()).lineLimit(2)
                    Text(record.item.displayArtist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Text(record.line).jCard().padding(.top, 2)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
        }
    }
}

/// Slide a finger along the letters to jump through the alphabet.
private struct AZScrubber: View {
    let letters: [String]
    let onPick: (String) -> Void
    @State private var current: String?
    @State private var voiceIndex = 0

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(letters, id: \.self) { l in
                    Text(l)
                        .font(.system(size: 11, weight: current == l ? .heavy : .semibold, design: .rounded))
                        .foregroundStyle(current == l ? Theme.accent : .secondary)
                        .scaleEffect(current == l ? 1.6 : 1)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let i = Int(v.location.x / max(1, geo.size.width) * CGFloat(letters.count))
                    let l = letters[max(0, min(letters.count - 1, i))]
                    if l != current {
                        withAnimation(.snappy(duration: 0.15)) { current = l }
                        onPick(l)
                    }
                }
                .onEnded { _ in withAnimation(.easeOut(duration: 0.3)) { current = nil } })
        }
        .frame(height: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A to Z")
        .accessibilityValue(letters.indices.contains(voiceIndex) ? letters[voiceIndex] : "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: voiceIndex = min(letters.count - 1, voiceIndex + 1)
            case .decrement: voiceIndex = max(0, voiceIndex - 1)
            @unknown default: break
            }
            if letters.indices.contains(voiceIndex) { onPick(letters[voiceIndex]) }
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

    /// The A to Z letter it files under ("#" for numbers and symbols).
    var letter: String {
        let c = sortKey.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).first
        guard let c, c.isASCII, c.isLetter else { return "#" }
        return String(c).uppercased()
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
            Ellipse()
                .fill(RadialGradient(colors: [.black.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: size.width * 0.45))
                .frame(width: size.width * 0.95, height: 14).offset(y: 5)
            ZStack {
                front.opacity(flipped ? 0 : 1)
                FlowBack(record: record, onDetails: onDetails)
                    .frame(width: max(size.width, 200), height: max(size.height, 200))
                    .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                    .opacity(flipped ? 1 : 0)
            }
            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        }
    }

    private var size: CGSize {
        switch record.medium {
        case .lp, .other: CGSize(width: 240, height: 240)
        case .single: CGSize(width: 168, height: 168)
        case .cd: CGSize(width: 216, height: 192)
        case .cassette: CGSize(width: 140, height: 216)
        case .dvd: CGSize(width: 164, height: 230)
        }
    }

    @ViewBuilder private var front: some View {
        switch record.medium {
        case .lp, .single, .other:
            ZStack {
                if isCentre {
                    VinylDisc(record: record, size: size.width * 0.96, sharp: sharp)
                        .offset(x: settled ? size.width * 0.42 : 0)
                }
                Cover(record: record, sharp: sharp)
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.25)).frame(height: 1.5) }
                    .overlay(Rectangle().strokeBorder(.black.opacity(0.15), lineWidth: 0.5))
            }
        case .cd:
            ZStack {
                if isCentre {
                    CompactDisc(size: size.height * 0.92)
                        .offset(x: settled ? size.width * 0.38 : 0)
                }
                JewelCase(record: record, size: size, sharp: sharp)
            }
        case .cassette:
            ZStack {
                if isCentre {
                    // In a tall case the tape stands on its side and comes out of the open
                    // right-hand edge, like a real one, label reading down like a spine.
                    CassetteShell(record: record, width: size.height * 0.88)
                        .rotationEffect(.degrees(90))
                        .offset(x: settled ? size.width * 0.62 : 0)
                }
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

/// A record in its Discogs colour (picture discs show the art). Also peeks out of sleeves on the Coloured vinyl page.
struct VinylDisc: View {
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
            record.copies > 1 ? "You have \(record.copies) copies" : nil,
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
