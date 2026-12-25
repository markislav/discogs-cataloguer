import SwiftUI
import CatalogCore

/// An illustration of her record corner (framed print, neon record and DJ cat, the record clock,
/// wall CD player, turntable and crates) with a random record from her collection on the "Now
/// playing" ledge, a CD on the little wall shelf and another record facing out of a crate. Tap the scene for another pick, or the record for its details.
struct StereoView: View {
    let items: [DiscogsItem]
    var onOpen: (DiscogsItem) -> Void = { _ in }

    @State private var nowPlaying: DiscogsItem?
    @State private var cds: [DiscogsItem] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    /// The scene is drawn on a 360 × 430 canvas and scaled to the width it's given.
    private let canvas = CGSize(width: 360, height: 430)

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
        // First draw: the record that's really on the turntable, when one is. Taps shuffle as before.
        let playing = animated ? nil : PlayLogStore.shared.nowPlaying.flatMap { np in items.first { $0.releaseId == np.releaseId } }
        let pick = playing ?? (vinyl.isEmpty ? owned : vinyl).randomElement()
        // The CD for the wall shelf, then another LP to face out of a crate.
        let cdPicks = [(discs.isEmpty ? owned : discs).randomElement(),
                       (vinyl.isEmpty ? owned : vinyl).filter { $0.id != pick?.id }.randomElement()].compactMap { $0 }
        withAnimation(animated && !reduceMotion ? .spring(duration: 0.5) : nil) {
            nowPlaying = pick
            cds = cdPicks
        }
    }

    // MARK: Scene

    private var wall: Color { scheme == .dark ? Color(hex: 0x2B2A33) : Color(hex: 0xECEBF0) }

    private var scene: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [wall, wall.opacity(0.88)], startPoint: .top, endPoint: .bottom)
            // Neon glow spilling onto the wall.
            RadialGradient(colors: [Color(hex: 0x2F7BFF).opacity(0.22), .clear], center: UnitPoint(x: 0.4, y: 0.2),
                           startRadius: 5, endRadius: 120)
            RadialGradient(colors: [Color(hex: 0x3FE0E8).opacity(0.2), .clear], center: UnitPoint(x: 0.78, y: 0.55),
                           startRadius: 5, endRadius: 130)

            framedPrint.offset(x: 16, y: 44)
            NeonRecord().frame(width: 96, height: 96).offset(x: 98, y: 38)
            recordClock.offset(x: 214, y: 6)
            goldDisc.offset(x: 212, y: 130)
            badge.offset(x: 234, y: 128)
            MiniGuitar().frame(width: 44, height: 48).offset(x: 272, y: 122)
            mediaPass.offset(x: 324, y: 124)

            speakerBar.offset(x: 4, y: 158)
            nowPlayingLedge.offset(x: 22, y: 156)
            cdShelf(cds.first).offset(x: 152, y: 160)
            wallCDPlayer.offset(x: 148, y: 222)
            NeonCat().frame(width: 96, height: 126).offset(x: 244, y: 140)

            sideboard.offset(x: 0, y: 320)
            crate(sleeves: 3).offset(x: 180, y: 262)
            crate(sleeves: 3, coverOf: cds.dropFirst().first).offset(x: 270, y: 262)
            preamp.offset(x: 170, y: 322)
            turntable.offset(x: 4, y: 282)
        }
    }

    /// The framed print: a woman sitting cross-legged, holding a red record up in front of her face.
    private var framedPrint: some View {
        let ink = Color(hex: 0x2F2C33)
        return ZStack {
            Rectangle().fill(Color(hex: 0x1C1A1E))
            Rectangle().fill(Color(hex: 0xF4EEE3)).padding(4)
            Canvas { ctx, _ in
                let skin = Color(hex: 0xF4EEE3)
                // Hair showing either side of the record.
                ctx.fill(Path(ellipseIn: CGRect(x: 24, y: 24, width: 22, height: 20)), with: .color(ink))
                // Neck and sloping shoulders in a black tee, with a gap before the trousers.
                ctx.fill(Path(CGRect(x: 33, y: 40, width: 4, height: 4)), with: .color(ink.opacity(0.35)))
                var shirt = Path()
                shirt.move(to: CGPoint(x: 31, y: 43))
                shirt.addQuadCurve(to: CGPoint(x: 21, y: 49), control: CGPoint(x: 24, y: 43))
                shirt.addLine(to: CGPoint(x: 24, y: 53)); shirt.addLine(to: CGPoint(x: 27, y: 52))
                shirt.addLine(to: CGPoint(x: 28, y: 66)); shirt.addLine(to: CGPoint(x: 42, y: 66))
                shirt.addLine(to: CGPoint(x: 43, y: 52)); shirt.addLine(to: CGPoint(x: 46, y: 53))
                shirt.addLine(to: CGPoint(x: 49, y: 49))
                shirt.addQuadCurve(to: CGPoint(x: 39, y: 43), control: CGPoint(x: 46, y: 43))
                shirt.closeSubpath()
                ctx.fill(shirt, with: .color(ink))
                // Crossed legs in black trousers: two knees out wide, shins crossing in front, bare feet.
                var legs = Path()
                legs.move(to: CGPoint(x: 28, y: 68)); legs.addLine(to: CGPoint(x: 42, y: 68))
                legs.addQuadCurve(to: CGPoint(x: 62, y: 78), control: CGPoint(x: 58, y: 68))
                legs.addQuadCurve(to: CGPoint(x: 35, y: 84), control: CGPoint(x: 52, y: 86))
                legs.addQuadCurve(to: CGPoint(x: 8, y: 78), control: CGPoint(x: 18, y: 86))
                legs.addQuadCurve(to: CGPoint(x: 28, y: 68), control: CGPoint(x: 12, y: 68))
                ctx.fill(legs, with: .color(ink))
                var shins = Path()
                shins.move(to: CGPoint(x: 14, y: 78)); shins.addQuadCurve(to: CGPoint(x: 50, y: 80), control: CGPoint(x: 32, y: 74))
                ctx.stroke(shins, with: .color(skin.opacity(0.5)), lineWidth: 0.6)
                for foot in [CGRect(x: 3, y: 77, width: 7, height: 3.5), CGRect(x: 60, y: 77, width: 7, height: 3.5)] {
                    ctx.fill(Path(ellipseIn: foot), with: .color(skin))
                    ctx.stroke(Path(ellipseIn: foot), with: .color(ink), lineWidth: 0.6)
                }
                // Bare arms: upper arm out to the side, forearm up, hand on the record's edge.
                for side in [-1.0, 1.0] {
                    var arm = Path()
                    arm.move(to: CGPoint(x: 35 + side * 12, y: 51))
                    arm.addLine(to: CGPoint(x: 35 + side * 21, y: 40))
                    arm.addLine(to: CGPoint(x: 35 + side * 13, y: 28))
                    ctx.stroke(arm, with: .color(ink), style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
                    ctx.stroke(arm, with: .color(skin), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
                // The record, with a few rays.
                ctx.fill(Path(ellipseIn: CGRect(x: 23, y: 17, width: 24, height: 24)), with: .color(Color(hex: 0xE5583F)))
                ctx.stroke(Path(ellipseIn: CGRect(x: 28, y: 22, width: 14, height: 14)), with: .color(ink.opacity(0.35)), lineWidth: 0.6)
                ctx.fill(Path(ellipseIn: CGRect(x: 32.5, y: 26.5, width: 5, height: 5)), with: .color(ink))
                var rays = Path()
                for (a, b) in [(CGPoint(x: 18, y: 15), CGPoint(x: 15, y: 12)), (CGPoint(x: 52, y: 15), CGPoint(x: 55, y: 12)),
                               (CGPoint(x: 35, y: 12), CGPoint(x: 35, y: 8))] {
                    rays.move(to: a); rays.addLine(to: b)
                }
                ctx.stroke(rays, with: .color(ink.opacity(0.7)), lineWidth: 1)
            }
            .frame(width: 70, height: 96)
        }
        .frame(width: 70, height: 96)
        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }

    /// The marbled pink record clock, telling the real time.
    private var recordClock: some View {
        TimelineView(.periodic(from: .now, by: 30)) { t in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: t.date)
            let minutes = Double(parts.minute ?? 0)
            let hours = Double((parts.hour ?? 0) % 12) + minutes / 60
            ZStack {
                Circle().fill(AngularGradient(colors: [Color(hex: 0xE7A6C6), Color(hex: 0xC77DB0), Color(hex: 0xB9A4DE),
                                                       Color(hex: 0xEFB3C9), Color(hex: 0xD98AB6), Color(hex: 0xA9B7E6),
                                                       Color(hex: 0xE7A6C6)], center: .center))
                    .opacity(0.9)
                Circle().fill(RadialGradient(colors: [.white.opacity(0.25), .clear], center: UnitPoint(x: 0.3, y: 0.3),
                                             startRadius: 0, endRadius: 60))
                Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                Circle().fill(Color(hex: 0xFAF8F6)).frame(width: 50, height: 50)
                ForEach(0..<12, id: \.self) { i in
                    Rectangle().fill(Color(hex: 0x3A3540)).frame(width: 1, height: i % 3 == 0 ? 4 : 2.5)
                        .offset(y: -21).rotationEffect(.degrees(Double(i) * 30))
                }
                Capsule().fill(Color(hex: 0xF4F1EE)).frame(width: 2.5, height: 36).offset(y: -15)
                    .rotationEffect(.degrees(minutes * 6))
                    .shadow(color: .black.opacity(0.25), radius: 0.5)
                Capsule().fill(Color(hex: 0xF4F1EE)).frame(width: 3, height: 24).offset(y: -9)
                    .rotationEffect(.degrees(hours * 30))
                    .shadow(color: .black.opacity(0.25), radius: 0.5)
                Circle().fill(Color(hex: 0x3A3540)).frame(width: 3, height: 3)
            }
            .frame(width: 116, height: 116)
            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
        }
    }

    private var goldDisc: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x16151A))
            Circle().fill(LinearGradient(colors: [Color(hex: 0xF4D27A), Color(hex: 0xB8892E)], startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                .frame(width: 11, height: 11).offset(y: -2)
            Rectangle().fill(Color(hex: 0xC9A24A)).frame(width: 10, height: 1.5).offset(y: 7)
        }
        .frame(width: 17, height: 22)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    private var badge: some View {
        ZStack {
            Circle().fill(Color(hex: 0x241E22))
            Circle().fill(LinearGradient(colors: [Color(hex: 0x9B3B33), Color(hex: 0x3A2A2C)], startPoint: .top, endPoint: .bottom))
                .padding(3)
            Rectangle().fill(Color(hex: 0xF0E4D8).opacity(0.8)).frame(width: 16, height: 2).offset(y: 5)
            Rectangle().fill(Color(hex: 0xF0E4D8).opacity(0.6)).frame(width: 10, height: 1.5).offset(y: -4)
        }
        .frame(width: 28, height: 28)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    private var mediaPass: some View {
        VStack(spacing: 2) {
            Rectangle().fill(Color(hex: 0xE04A6A)).frame(height: 8)
            Rectangle().fill(Color(hex: 0x2A2328)).frame(height: 5)
            Rectangle().fill(Color(hex: 0xE04A6A)).frame(height: 10)
        }
        .padding(2)
        .background(Color(hex: 0xF7E9EE))
        .frame(width: 18, height: 30)
        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
    }

    private var speakerBar: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(LinearGradient(colors: [.white, Color(hex: 0xDADADF)], startPoint: .leading, endPoint: .trailing))
            .frame(width: 10, height: 92)
            .shadow(color: .black.opacity(0.2), radius: 3, x: 1, y: 2)
    }

    private var nowPlayingLedge: some View {
        VStack(spacing: 3) {
            CoverImage(url: nowPlaying?.largeCover.flatMap(URL.init(string:)), title: nowPlaying?.displayTitle ?? "Now playing",
                       size: 112, cornerRadius: 2)
                .id(nowPlaying?.id)
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
            Text("NOW PLAYING")
                .font(.system(size: 13, weight: .heavy, design: .default))
                .foregroundStyle(scheme == .dark ? Color.white : Color(hex: 0x1C1A1E))
                .shadow(color: .black.opacity(0.2), radius: 0, x: 0.5, y: 1)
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

    /// The pink wall CD player, its speaker grille dotted, a disc spinning behind the window.
    private var wallCDPlayer: some View {
        TimelineView(.animation(paused: reduceMotion)) { t in
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xF5F1F3)).offset(x: 2, y: 1)
                RoundedRectangle(cornerRadius: 10).fill(Color(hex: 0xEBB3AE))
                Circle().fill(Color(hex: 0x141316)).frame(width: 40, height: 40)
                Circle().fill(AngularGradient(colors: [Color(hex: 0x2EC4B6), Color(hex: 0xF5E663), Color(hex: 0x3A86FF),
                                                       Color(hex: 0x80ED99), Color(hex: 0x2EC4B6)], center: .center))
                    .frame(width: 18, height: 18)
                    .rotationEffect(.degrees(spin(t.date, rpm: 30)))
                Circle().fill(Color(hex: 0x141316)).frame(width: 6, height: 6)
            }
            .frame(width: 64, height: 64)
            .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
        }
    }

    /// A black crate of LPs: sleeves standing inside, maybe one record facing out, the crate front over them.
    private func crate(sleeves: Int, coverOf item: DiscogsItem? = nil) -> some View {
        ZStack(alignment: .bottom) {
            // Records filed front to back, their tops showing over the crate; plastic outer sleeves catch the light.
            ForEach(0..<sleeves, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Self.sleeveColours[(i * 3 + 1) % Self.sleeveColours.count].opacity(0.9))
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.45)).frame(height: 1.5) }
                    .frame(width: 70, height: 60)
                    .offset(x: CGFloat((i * 5) % 7) - 3, y: -CGFloat(sleeves - i) * 3)
            }
            Group {
                if let item {
                    CoverImage(url: item.thumb.flatMap(URL.init(string:)), title: item.displayTitle, size: 62, cornerRadius: 1)
                        .id(item.id)
                } else {
                    Rectangle().fill(Color(hex: 0xE9EAEE)).frame(width: 62, height: 62)
                        .overlay(Rectangle().fill(Color(hex: 0x2A2830)).frame(width: 26, height: 6).offset(x: -12, y: -20))
                }
            }
            .overlay(Rectangle().strokeBorder(.white.opacity(0.4), lineWidth: 1))
            // Crate front, with a handle slot and a round sticker.
            ZStack {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x1D1B20))
                RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.12), lineWidth: 1)
                Capsule().fill(Color(hex: 0x0E0D10)).frame(width: 24, height: 5).offset(y: -9)
                Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1).frame(width: 12, height: 12).offset(x: 26, y: 4)
            }
            .frame(width: 86, height: 34)
        }
        .frame(width: 86, height: 72, alignment: .bottom)
        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }

    private var preamp: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0x111013))
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Color(hex: 0x3A383E)).frame(width: 5, height: 5) }
            }
            .offset(y: 2)
        }
        .frame(width: 38, height: 14)
    }

    private static let sleeveHex: [UInt32] = [0xE8E1D6, 0xC94C3C, 0x2F3A4A, 0xF0C24B, 0x8A9BA8, 0xD9CBB5, 0x4B6B5C,
                                              0xE07A5F, 0x3D3B40, 0xB8C4CC]
    private static let sleeveColours: [Color] = sleeveHex.map { Color(hex: $0) }

    /// The black cube shelf: its top seen from slightly above, then the front with records in the cubbies.
    private var sideboard: some View {
        ZStack(alignment: .top) {
            Trapezoid(inset: 0.02).fill(LinearGradient(colors: [Color(hex: 0x2A272D), Color(hex: 0x1F1D22)],
                                                       startPoint: .top, endPoint: .bottom))
                .frame(width: 360, height: 30)
            ZStack(alignment: .top) {
                Rectangle().fill(Color(hex: 0x161418))
                HStack(spacing: 1) {
                    ForEach(0..<68, id: \.self) { i in
                        Rectangle().fill(Self.sleeveColours[(i * 7) % Self.sleeveColours.count].opacity(0.55))
                            .frame(width: 4.3, height: CGFloat(60 + (i * 5) % 8))
                    }
                }
                .padding(.top, 10)
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in
                        Rectangle().fill(Color(hex: 0x161418)).frame(width: 6)
                        Spacer(minLength: 0)
                    }
                    Rectangle().fill(Color(hex: 0x161418)).frame(width: 6)
                }
            }
            .frame(width: 360, height: 80)
            .offset(y: 30)
        }
        .frame(width: 360, height: 110, alignment: .top)
    }

    /// The turntable lying on the shelf, seen from slightly above: a light blue record spinning at 33⅓
    /// under the clear lid.
    private var turntable: some View {
        TimelineView(.animation(paused: reduceMotion)) { t in
            ZStack(alignment: .topLeading) {
                // Plinth: top face in perspective, then its front edge.
                Trapezoid(inset: 0.05).fill(Color(hex: 0x1A181C)).frame(width: 168, height: 54).offset(y: 10)
                Rectangle().fill(Color(hex: 0x0E0D10)).frame(width: 168, height: 9).offset(y: 64)
                // Platter and record, squashed into an oval by the viewing angle.
                ZStack {
                    Circle().fill(Color(hex: 0x0E0D10)).padding(-4)
                    Circle().fill(Color(hex: 0x9CCFE6))
                    ForEach(1..<4, id: \.self) { i in
                        Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.8).padding(CGFloat(i) * 8)
                    }
                    Capsule().fill(.white.opacity(0.45)).frame(width: 4, height: 30).offset(y: -24)
                    Circle().fill(Color(hex: 0xC6D9E4)).frame(width: 22, height: 22)
                    Circle().fill(Color(hex: 0x0E0D10)).frame(width: 3, height: 3)
                }
                .frame(width: 90, height: 90)
                .rotationEffect(.degrees(spin(t.date, rpm: 33.3)))
                .scaleEffect(x: 1, y: 0.42)
                .offset(x: 24, y: -8)
                // Tonearm, from its base at the back right onto the record.
                Path { p in
                    p.move(to: CGPoint(x: 140, y: 22))
                    p.addLine(to: CGPoint(x: 134, y: 44))
                    p.addLine(to: CGPoint(x: 106, y: 48))
                }
                .stroke(Color(hex: 0xC9CDD2), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                Circle().fill(Color(hex: 0x6A6A72)).frame(width: 8, height: 8).offset(x: 136, y: 18)
                Circle().fill(Color(hex: 0x3FE0E8)).frame(width: 4, height: 4).offset(x: 104, y: 46)
                    .shadow(color: Color(hex: 0x3FE0E8), radius: 3)
                // Power light and speed buttons on the front edge.
                Circle().fill(Color(hex: 0xFF3B30)).frame(width: 4, height: 4).offset(x: 16, y: 66.5)
                    .shadow(color: .red, radius: 3)
                Capsule().fill(Color(hex: 0x3A383E)).frame(width: 10, height: 3).offset(x: 130, y: 67)
                Capsule().fill(Color(hex: 0x3A383E)).frame(width: 10, height: 3).offset(x: 144, y: 67)
                // Clear dust cover: a lighter outline with a soft reflection.
                Trapezoid(inset: 0.05).stroke(.white.opacity(0.32), lineWidth: 1.2).frame(width: 168, height: 54).offset(y: 10)
                Trapezoid(inset: 0.05).fill(LinearGradient(colors: [.white.opacity(0.12), .clear], startPoint: .topLeading,
                                                           endPoint: .center))
                    .frame(width: 168, height: 54).offset(y: 10)
            }
            .frame(width: 172, height: 76, alignment: .topLeading)
        }
    }

    private func spin(_ date: Date, rpm: Double) -> Double {
        reduceMotion ? 0 : (date.timeIntervalSinceReferenceDate * rpm / 60 * 360).truncatingRemainder(dividingBy: 360)
    }
}

/// The blue neon record on her wall, with a yellow tonearm.
private struct NeonRecord: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.12)) { t in
            let flicker = reduceMotion ? 1 : (Int(t.date.timeIntervalSinceReferenceDate * 8) % 61 == 0 ? 0.6 : 1)
            Canvas { ctx, size in
                let s = size.width / 96
                func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
                func neon(_ path: Path, _ colour: Color, width: Double = 3) {
                    var glow = ctx
                    glow.addFilter(.blur(radius: 5 * s))
                    glow.stroke(path, with: .color(colour.opacity(0.9 * flicker)), lineWidth: width * 2.2 * s)
                    ctx.stroke(path, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: width * 0.5 * s, lineCap: .round))
                    ctx.stroke(path, with: .color(colour.opacity(flicker)), style: StrokeStyle(lineWidth: width * s, lineCap: .round))
                }
                let blue = Color(hex: 0x2F7BFF), light = Color(hex: 0x6FB6FF)
                let c = pt(44, 52)
                var outer = Path(); outer.addArc(center: c, radius: 38 * s, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
                neon(outer, blue, width: 3.5)
                func arc(_ r: Double, _ from: Double, _ to: Double) -> Path {
                    var p = Path()
                    for step in 0...16 {
                        let angle = CGFloat((from + (to - from) * Double(step) / 16) * Double.pi / 180)
                        let radius = CGFloat(r) * s
                        let point = CGPoint(x: c.x + radius * cos(angle), y: c.y + radius * sin(angle))
                        if step == 0 { p.move(to: point) } else { p.addLine(to: point) }
                    }
                    return p
                }
                for (r, from, to) in [(29.0, 150.0, 240.0), (29.0, 330.0, 60.0 + 360), (20.0, 165.0, 225.0), (20.0, 345.0, 45.0 + 360)] {
                    neon(arc(r, from, to), light, width: 2.4)
                }
                var label = Path(); label.addEllipse(in: CGRect(x: c.x - 11 * s, y: c.y - 11 * s, width: 22 * s, height: 22 * s))
                neon(label, light, width: 2.6)
                // Tonearm: a curl at the pivot, then the arm sweeping onto the record.
                var arm = Path()
                arm.move(to: pt(48, 18)); arm.addQuadCurve(to: pt(64, 16), control: pt(54, 8))
                arm.addQuadCurve(to: pt(78, 26), control: pt(72, 22))
                neon(arm, Color(hex: 0xFFE14D), width: 3)
                var pivot = Path(); pivot.addEllipse(in: CGRect(origin: pt(76, 22), size: CGSize(width: 14 * s, height: 14 * s)))
                neon(pivot, Color(hex: 0xFFE14D), width: 3)
            }
        }
    }
}

/// The mini guitar on the wall: a black, sticker-covered body with a wooden neck.
private struct MiniGuitar: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 52
            func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            var neck = Path(); neck.move(to: pt(18, 38)); neck.addLine(to: pt(46, 6))
            ctx.stroke(neck, with: .color(Color(hex: 0xC08A4E)), style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))
            var head = Path(); head.move(to: pt(44, 8)); head.addLine(to: pt(50, 2))
            ctx.stroke(head, with: .color(Color(hex: 0xD9A86A)), style: StrokeStyle(lineWidth: 4 * s, lineCap: .round))
            var body = Path()
            body.addEllipse(in: CGRect(origin: pt(2, 32), size: CGSize(width: 22 * s, height: 18 * s)))
            body.addEllipse(in: CGRect(origin: pt(10, 26), size: CGSize(width: 18 * s, height: 16 * s)))
            ctx.fill(body, with: .color(Color(hex: 0x17161A)))
            for (x, y, w, colour) in [(6.0, 38.0, 6.0, 0xE8E1D6), (14.0, 32.0, 5.0, 0xC94C3C), (12.0, 42.0, 5.0, 0x8A9BA8)] as [(Double, Double, Double, UInt32)] {
                ctx.fill(Path(CGRect(origin: pt(x, y), size: CGSize(width: w * s, height: 3.5 * s))), with: .color(Color(hex: colour).opacity(0.8)))
            }
            var strings = Path(); strings.move(to: pt(14, 41)); strings.addLine(to: pt(46, 6))
            ctx.stroke(strings, with: .color(.white.opacity(0.5)), lineWidth: 0.5 * s)
        }
        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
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

                // Body: shoulders and sides in pink, arms reaching down to the decks.
                var body = Path()
                body.move(to: pt(36, 60)); body.addQuadCurve(to: pt(30, 88), control: pt(31, 70))
                body.move(to: pt(62, 60)); body.addQuadCurve(to: pt(68, 88), control: pt(67, 70))
                body.move(to: pt(40, 64)); body.addLine(to: pt(49, 72)); body.addLine(to: pt(58, 64))
                neon(body, Color(hex: 0xFF4FA3))
                var arms = Path()
                arms.move(to: pt(34, 70)); arms.addQuadCurve(to: pt(22, 96), control: pt(22, 78))
                arms.move(to: pt(64, 70)); arms.addQuadCurve(to: pt(70, 96), control: pt(74, 80))
                neon(arms, Color(hex: 0xFF4FA3), width: 2.4)
                // Decks with a pink record.
                var deck = Path()
                deck.addRoundedRect(in: CGRect(origin: pt(10, 90), size: CGSize(width: 78 * s, height: 24 * s)), cornerSize: CGSize(width: 6 * s, height: 6 * s))
                neon(deck, Color(hex: 0x3FE0E8))
                var record = Path()
                record.addEllipse(in: CGRect(origin: pt(54, 94), size: CGSize(width: 18 * s, height: 16 * s)))
                neon(record, Color(hex: 0xFF4FA3), width: 2)
                var paws = Path()
                paws.addEllipse(in: CGRect(origin: pt(17, 93), size: CGSize(width: 9 * s, height: 6 * s)))
                paws.addEllipse(in: CGRect(origin: pt(66, 93), size: CGSize(width: 9 * s, height: 6 * s)))
                neon(paws, .white, width: 2)
            }
        }
    }
}

private struct Trapezoid: Shape {
    /// How far in the top corners sit, as a share of the width.
    var inset: CGFloat = 0.12
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * inset, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - r.width * inset, y: r.minY))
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
