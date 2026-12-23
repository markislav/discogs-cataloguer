import SwiftUI

/// The opening: flicking through a crate of her records, one sleeve at a time, until one is
/// pulled out and the app's name appears. Plays while the collection loads; tap to skip.
struct CrateDigSplash: View {
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var covers = SplashCovers.saved
    @State private var flipped = 0
    @State private var pulled = false
    @State private var showName = false

    private let sleeve: CGFloat = 230
    private var count: Int { max(covers.count, 5) }

    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            // A warm pool of light over the crate.
            RadialGradient(colors: [Theme.accent.opacity(0.18), .clear], center: .center, startRadius: 10, endRadius: 320)
                .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()
                crate
                VStack(spacing: 4) {
                    Text("Christine's Crate")
                        .font(.system(size: 30, weight: .black, design: .rounded))
                    Text("Digging…").font(.subheadline).foregroundStyle(.secondary)
                }
                .opacity(showName ? 1 : 0)
                .offset(y: showName ? 0 : 10)
                Spacer()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onFinished() }
        .task { await play() }
    }

    /// The sleeves standing in the crate, the front of the crate over their lower half.
    private var crate: some View {
        ZStack(alignment: .bottom) {
            ForEach(0..<count, id: \.self) { i in
                sleeveView(i)
                    .zIndex(Double(count - i) + (isPulled(i) ? 100 : 0))
            }
            // Crate front: dark wood with a handle slot.
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [Color(hex: 0x3A2A22), Color(hex: 0x24191A)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.08), lineWidth: 1)
                Capsule().fill(.black.opacity(0.55)).frame(width: 70, height: 12).offset(y: -18)
            }
            .frame(width: sleeve + 40, height: 96)
            .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            .zIndex(50)
        }
        .frame(width: sleeve + 40, height: sleeve + 90, alignment: .bottom)
    }

    private func isPulled(_ i: Int) -> Bool { pulled && i == count - 1 }

    @ViewBuilder private func sleeveView(_ i: Int) -> some View {
        let depth = CGFloat(i)
        let isDown = i < flipped
        Group {
            if i < covers.count {
                CoverImage(url: URL(string: covers[i].url), title: covers[i].title, size: sleeve, cornerRadius: 4)
            } else {
                SleeveArt(title: "Crate \(i)", size: sleeve).clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        // A clear outer sleeve catching the light along the top.
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.35)).frame(height: 2) }
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.15), lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
        // Further back sleeves sit a little higher and smaller.
        .scaleEffect(isPulled(i) ? 1.08 : 1 - depth * 0.025)
        .offset(y: isPulled(i) ? -110 : -depth * 9 - 40)
        // Flicked forward: tipped a little toward her and dropped against the crate front, as when
        // flipping through with a finger. Gentle angle and perspective so it stays inside the crate.
        .rotation3DEffect(.degrees(isDown ? -28 : 0), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.12)
        .offset(y: isDown ? 34 + depth * 4 : 0)
        .brightness(isDown ? -0.22 : 0)
    }

    private func play() async {
        if reduceMotion {
            flipped = count - 1; pulled = true; showName = true
            try? await Task.sleep(for: .seconds(1.0))
            onFinished()
            return
        }
        // Slow enough to see each cover go by (the owner asked for a little slower).
        try? await Task.sleep(for: .seconds(0.4))
        for _ in 0..<(count - 1) {
            withAnimation(.easeIn(duration: 0.26)) { flipped += 1 }
            try? await Task.sleep(for: .seconds(0.3))
        }
        withAnimation(.spring(duration: 0.6, bounce: 0.3)) { pulled = true }
        withAnimation(.easeOut(duration: 0.4).delay(0.2)) { showName = true }
        try? await Task.sleep(for: .seconds(1.3))
        onFinished()
    }
}
