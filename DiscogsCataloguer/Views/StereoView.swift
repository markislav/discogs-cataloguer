import SwiftUI
import CatalogCore

/// An illustration of her record corner (wall cassette, framed print, neon DJ cat, wall CD player,
/// turntable) with a random record from her collection on the "Now playing" ledge and two CDs on
/// the little wall shelves. Tap the scene for another pick, or the record for its details.
struct StereoView: View {
    let items: [DiscogsItem]
    var onOpen: (DiscogsItem) -> Void = { _ in }

    @State private var nowPlaying: DiscogsItem?
    @State private var cds: [DiscogsItem] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    /// The scene is drawn on a 360 × 380 canvas and scaled to the width it's given.
    private let canvas = CGSize(width: 360, height: 380)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let scale = geo.size.width / canvas.width
                scene
                    .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
                    .scaleEffect(scale, anchor: .topLeading)
            }
            .aspectRatio(canvas.width / canvas.height, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .contentShape(RoundedRectangle(cornerRadius: 22))
            .onTapGesture { shuffle() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(nowPlaying.map { "Now playing: \($0.displayTitle)" } ?? "Your record corner")
            .accessibilityHint("Double tap for another record")
            .accessibilityAddTraits(.isButton)

            if let record = nowPlaying {
                Button { onOpen(record) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform").foregroundStyle(Theme.accent)
                            .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Now playing").jCard()
                            Text(record.displayTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "shuffle").foregroundStyle(.secondary)
                            .onTapGesture { shuffle() }
                            .accessibilityLabel("Another record")
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear { if nowPlaying == nil { shuffle(animated: false) } }
        .onChange(of: items.count) { _, _ in if nowPlaying == nil { shuffle(animated: false) } }
    }

    private func shuffle(animated: Bool = true) {
        let owned = items.filter { $0.kind == .collection && !($0.thumb ?? "").isEmpty }
        let vinyl = owned.filter { CrateStats.format(of: $0.formats) == "Vinyl" }
        let discs = owned.filter { CrateStats.format(of: $0.formats) == "CD" }
        let pick = (vinyl.isEmpty ? owned : vinyl).randomElement()
        let cdPicks = Array((discs.isEmpty ? owned : discs).shuffled().prefix(2))
        withAnimation(animated && !reduceMotion ? .spring(duration: 0.5) : nil) {
            nowPlaying = pick
            cds = cdPicks
        }
    }

    // MARK: Scene

    private var wall: Color { scheme == .dark ? Color(hex: 0x2B2430) : Color(hex: 0xEFE6DA) }

    private var scene: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [wall, wall.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            // A warm glow from the neon sign.
            RadialGradient(colors: [Color(hex: 0xFF4FA3).opacity(0.18), .clear], center: UnitPoint(x: 0.82, y: 0.25),
                           startRadius: 5, endRadius: 170)

            wallCassette.offset(x: 18, y: 26)
            framedPrint.offset(x: 150, y: 14)
            NeonCat().frame(width: 96, height: 128).offset(x: 250, y: 12)

            nowPlayingLedge.offset(x: 22, y: 120)
            cdShelf(cds.first).offset(x: 160, y: 140)
            cdShelf(cds.dropFirst().first).offset(x: 160, y: 204)
            wallCDPlayer.offset(x: 232, y: 162)
            crate.offset(x: 214, y: 236)

            cabinet.offset(x: 0, y: 300)
            turntable.offset(x: 16, y: 262)
        }
    }

    private var wallCassette: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x3A3A3E))
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x4A4A50)).frame(width: 84, height: 30).offset(y: -8)
            HStack(spacing: 30) {
                Circle().strokeBorder(Color(hex: 0x2A2A2E), lineWidth: 4).frame(width: 18, height: 18)
                Circle().strokeBorder(Color(hex: 0x2A2A2E), lineWidth: 4).frame(width: 18, height: 18)
            }
            .offset(y: -8)
            Trapezoid().fill(Color(hex: 0x323236)).frame(width: 70, height: 16).offset(y: 22)
        }
        .frame(width: 118, height: 76)
        .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
    }

    private var framedPrint: some View {
        ZStack {
            Rectangle().fill(Color(hex: 0x1C1A1E))
            Rectangle().fill(Color(hex: 0xF7F3EC)).padding(5)
            // A figure holding a red record up to her face, in a few strokes.
            Circle().fill(Color(hex: 0xE85B4A)).frame(width: 26, height: 26).offset(y: -22)
            Circle().fill(Color(hex: 0x1C1A1E)).frame(width: 4, height: 4).offset(y: -22)
            Path { p in
                p.move(to: CGPoint(x: 26, y: 62)); p.addQuadCurve(to: CGPoint(x: 52, y: 62), control: CGPoint(x: 39, y: 50))
                p.move(to: CGPoint(x: 22, y: 92)); p.addQuadCurve(to: CGPoint(x: 56, y: 92), control: CGPoint(x: 39, y: 70))
            }
            .stroke(Color(hex: 0x3A3A3E), lineWidth: 1.5)
            .frame(width: 78, height: 104)
        }
        .frame(width: 78, height: 104)
        .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
    }

    private var nowPlayingLedge: some View {
        VStack(spacing: 2) {
            CoverImage(url: nowPlaying?.thumb.flatMap(URL.init(string:)), title: nowPlaying?.displayTitle ?? "Now playing",
                       size: 122, cornerRadius: 2)
                .id(nowPlaying?.id)
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
            Text("NOW PLAYING")
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 0, x: 1, y: 1.5)
            Rectangle().fill(.white.opacity(0.7)).frame(width: 130, height: 3)
        }
        .onTapGesture { if let nowPlaying { onOpen(nowPlaying) } }
    }

    private func cdShelf(_ item: DiscogsItem?) -> some View {
        VStack(spacing: 0) {
            CoverImage(url: item?.thumb.flatMap(URL.init(string:)), title: item?.displayTitle ?? "CD", size: 50, cornerRadius: 1)
                .id(item?.id)
                .overlay(Rectangle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            Rectangle().fill(Color(hex: 0x1C1A1E)).frame(width: 56, height: 4)
        }
        .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
    }

    private var wallCDPlayer: some View {
        TimelineView(.animation(paused: reduceMotion)) { t in
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xF2B8C6))
                Circle().fill(AngularGradient(colors: [Color(hex: 0xD9D9DE), Color(hex: 0xF5F0D8), Color(hex: 0xBFC6D6),
                                                       Color(hex: 0xF0D9E8), Color(hex: 0xD9D9DE)], center: .center))
                    .frame(width: 44, height: 44)
                    .rotationEffect(.degrees(spin(t.date, rpm: 30)))
                Circle().fill(Color(hex: 0xF2B8C6)).frame(width: 10, height: 10)
            }
            .frame(width: 62, height: 62)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
        }
    }

    private var crate: some View {
        ZStack(alignment: .bottom) {
            // Sleeves standing in the crate.
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(0..<16, id: \.self) { i in
                    Rectangle()
                        .fill(Self.sleeveColours[i % Self.sleeveColours.count])
                        .frame(width: 5.5, height: CGFloat(40 + (i * 7) % 12))
                }
            }
            .padding(.bottom, 14)
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x1C1A1E)).frame(width: 120, height: 30)
        }
        .frame(width: 124, height: 66, alignment: .bottom)
    }

    private static let sleeveHex: [UInt32] = [0xE8E1D6, 0xC94C3C, 0x2F3A4A, 0xF0C24B, 0x8A9BA8, 0xD9CBB5, 0x4B6B5C,
                                              0xE07A5F, 0x3D3B40, 0xB8C4CC]
    private static let sleeveColours: [Color] = sleeveHex.map { Color(hex: $0) }

    private var cabinet: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Color(hex: 0x19171B))
            // Record spines in the cubbies.
            HStack(spacing: 1) {
                ForEach(0..<60, id: \.self) { i in
                    Rectangle().fill(Self.sleeveColours[(i * 7) % Self.sleeveColours.count].opacity(0.55))
                        .frame(width: 5, height: 58)
                }
            }
            .padding(.top, 14)
            Rectangle().fill(Color(hex: 0x2A272D)).frame(height: 6)
        }
        .frame(width: 360, height: 80)
    }

    private var turntable: some View {
        TimelineView(.animation(paused: reduceMotion)) { t in
            ZStack(alignment: .topLeading) {
                // Plinth and clear dust cover.
                RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x141216)).frame(width: 190, height: 82).offset(y: 18)
                RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.35), lineWidth: 1.5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.06)))
                    .frame(width: 194, height: 96).offset(x: -2, y: 6)
                // The light blue record, spinning at 33⅓.
                ZStack {
                    Circle().fill(Color(hex: 0x8ED3DE))
                    ForEach(1..<4, id: \.self) { i in
                        Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.7).padding(CGFloat(i) * 7)
                    }
                    Capsule().fill(.white.opacity(0.35)).frame(width: 3, height: 26).offset(y: -18)
                    Circle().fill(Color(hex: 0xBFC3C2)).frame(width: 22, height: 22)
                    Circle().fill(Color(hex: 0x141216)).frame(width: 3, height: 3)
                }
                .frame(width: 74, height: 74)
                .rotationEffect(.degrees(spin(t.date, rpm: 33.3)))
                .offset(x: 34, y: 22)
                // Tonearm resting on the record.
                Path { p in
                    p.move(to: CGPoint(x: 160, y: 32))
                    p.addLine(to: CGPoint(x: 150, y: 70))
                    p.addLine(to: CGPoint(x: 112, y: 78))
                }
                .stroke(Color(hex: 0xC9CDD2), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                Circle().fill(Color(hex: 0x3FE0E8)).frame(width: 4, height: 4).offset(x: 110, y: 76)
                    .shadow(color: Color(hex: 0x3FE0E8), radius: 3)
                // Little red power light.
                Circle().fill(Color(hex: 0xFF3B30)).frame(width: 4, height: 4).offset(x: 20, y: 90)
                    .shadow(color: .red, radius: 3)
            }
            .frame(width: 200, height: 104, alignment: .topLeading)
        }
    }

    private func spin(_ date: Date, rpm: Double) -> Double {
        reduceMotion ? 0 : (date.timeIntervalSinceReferenceDate * rpm / 60 * 360).truncatingRemainder(dividingBy: 360)
    }
}

/// The neon DJ cat on her wall: white outline, yellow headphones, pink body, cyan decks.
private struct NeonCat: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.12)) { t in
            // A gentle neon hum (a rare flicker), not a strobe.
            let flicker = reduceMotion ? 1 : (Int(t.date.timeIntervalSinceReferenceDate * 8) % 47 == 0 ? 0.55 : 1)
            Canvas { ctx, size in
                let s = size.width / 96
                func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }

                func neon(_ path: Path, _ colour: Color, width: Double = 3) {
                    var glow = ctx
                    glow.addFilter(.blur(radius: 5 * s))
                    glow.stroke(path, with: .color(colour.opacity(0.9 * flicker)), lineWidth: width * 2.2 * s)
                    ctx.stroke(path, with: .color(.white.opacity(0.95)), style: StrokeStyle(lineWidth: width * 0.55 * s, lineCap: .round, lineJoin: .round))
                    ctx.stroke(path, with: .color(colour.opacity(flicker)), style: StrokeStyle(lineWidth: width * s, lineCap: .round, lineJoin: .round))
                }

                // Head and ears.
                var head = Path()
                head.move(to: pt(26, 34)); head.addLine(to: pt(28, 8)); head.addLine(to: pt(40, 22))
                head.addQuadCurve(to: pt(58, 22), control: pt(49, 18))
                head.addLine(to: pt(70, 8)); head.addLine(to: pt(72, 34))
                head.addQuadCurve(to: pt(26, 34), control: pt(49, 66))
                neon(head, .white)

                // Happy eyes, mouth and whiskers.
                var face = Path()
                face.move(to: pt(36, 36)); face.addQuadCurve(to: pt(44, 36), control: pt(40, 31))
                face.move(to: pt(54, 36)); face.addQuadCurve(to: pt(62, 36), control: pt(58, 31))
                face.move(to: pt(44, 44)); face.addQuadCurve(to: pt(54, 44), control: pt(49, 50))
                face.move(to: pt(22, 42)); face.addLine(to: pt(32, 43))
                face.move(to: pt(76, 42)); face.addLine(to: pt(66, 43))
                neon(face, .white, width: 2)

                // Headphones.
                var phones = Path()
                phones.move(to: pt(22, 34)); phones.addQuadCurve(to: pt(76, 34), control: pt(49, -6))
                neon(phones, Color(hex: 0xFFD23F))
                var cups = Path()
                cups.addRoundedRect(in: CGRect(origin: pt(16, 30), size: CGSize(width: 10 * s, height: 16 * s)), cornerSize: CGSize(width: 4 * s, height: 4 * s))
                cups.addRoundedRect(in: CGRect(origin: pt(72, 30), size: CGSize(width: 10 * s, height: 16 * s)), cornerSize: CGSize(width: 4 * s, height: 4 * s))
                neon(cups, Color(hex: 0xFFD23F))

                // Body and paws.
                var body = Path()
                body.addRoundedRect(in: CGRect(origin: pt(32, 58), size: CGSize(width: 34 * s, height: 30 * s)), cornerSize: CGSize(width: 10 * s, height: 10 * s))
                neon(body, Color(hex: 0xFF4FA3))

                // Decks with a pink record.
                var deck = Path()
                deck.addRoundedRect(in: CGRect(origin: pt(10, 90), size: CGSize(width: 78 * s, height: 24 * s)), cornerSize: CGSize(width: 6 * s, height: 6 * s))
                neon(deck, Color(hex: 0x3FE0E8))
                var record = Path()
                record.addEllipse(in: CGRect(origin: pt(54, 94), size: CGSize(width: 18 * s, height: 16 * s)))
                neon(record, Color(hex: 0xFF4FA3), width: 2)
                var paws = Path()
                paws.move(to: pt(34, 84)); paws.addLine(to: pt(30, 96))
                paws.move(to: pt(64, 84)); paws.addLine(to: pt(62, 96))
                neon(paws, .white, width: 2)
            }
        }
    }
}

private struct Trapezoid: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.12, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
