import SwiftUI
import CatalogCore

/// The record corner is hidden under the bottom of the stats page.
/// Pull past the end and a record starts rising out of its sleeve;
/// hold it there and the corner slides up from below.
extension View {
    @ViewBuilder func hiddenRecordCorner(items: [DiscogsItem]) -> some View {
        if #available(iOS 18, *) {
            modifier(HiddenRecordCorner(items: items))
        } else {
            self
        }
    }
}

@available(iOS 18, *)
private struct HiddenRecordCorner: ViewModifier {
    let items: [DiscogsItem]

    /// Small bounces at the bottom show nothing; the hint only starts past this.
    private let quiet: CGFloat = 40
    /// How far past the bottom she has to pull before the hold starts counting.
    private let reach: CGFloat = 120
    /// Long enough that a fling's bounce (gone in about a third of a second) never counts.
    private let holdTime = 0.8

    @State private var pull: CGFloat = 0
    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var revealed = false
    @State private var found = 0

    func body(content: Self.Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self, of: Self.overscroll) { (_: CGFloat, new: CGFloat) in
                pull = new
                update()
            }
            .overlay(alignment: .bottom) { hint }
            .sensoryFeedback(.success, trigger: found)
            .fullScreenCover(isPresented: $revealed) {
                RecordCorner(items: items)
            }
    }

    private var hint: some View {
        let past: CGFloat = pull - quiet
        let rise: CGFloat = min(1, max(0, past / (reach - quiet)))
        let shown: Double = Double(min(1, max(0, past / 40)))
        return PeekingRecord(rise: rise, holding: holding, holdTime: holdTime)
            .padding(.bottom, 10)
            .opacity(shown)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// How far the page has been dragged past its last row.
    private static func overscroll(_ geo: ScrollGeometry) -> CGFloat {
        let bottom: CGFloat = geo.contentSize.height + geo.contentInsets.bottom - geo.containerSize.height
        let end: CGFloat = max(bottom, -geo.contentInsets.top)
        return max(0, geo.contentOffset.y - end)
    }

    /// Start the hold once she's pulled far enough; drop it the moment the page springs back.
    /// (The scroll phase isn't reported reliably for lists, so staying pulled is the signal.)
    private func update() {
        let shouldHold = pull >= reach && !revealed
        guard shouldHold != holding else { return }
        holding = shouldHold
        holdTask?.cancel()
        guard shouldHold else { return }
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(holdTime))
            guard !Task.isCancelled, holding else { return }
            holding = false
            found += 1
            revealed = true
        }
    }
}

/// A record easing out of its sleeve as she pulls, then spinning while she holds.
private struct PeekingRecord: View {
    let rise: CGFloat
    let holding: Bool
    let holdTime: Double

    @State private var fill: CGFloat = 0

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .bottom) {
                // The record, sliding up out of the sleeve.
                ZStack {
                    Circle().fill(.black)
                    ForEach(0..<4) { i in
                        Circle().stroke(.white.opacity(0.08), lineWidth: 0.6)
                            .padding(CGFloat(4 + i * 4))
                    }
                    Circle().fill(Theme.accent).frame(width: 16, height: 16)
                    Circle().fill(.black).frame(width: 3, height: 3)
                    Circle()
                        .trim(from: 0, to: fill)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(-5)
                }
                .frame(width: 48, height: 48)
                .rotationEffect(.degrees(holding ? 360 : 0))
                .animation(holding ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                           value: holding)
                .offset(y: -4 - 24 * rise)

                // The sleeve it's coming out of.
                RoundedRectangle(cornerRadius: 3)
                    .fill(Theme.accent.gradient)
                    .frame(width: 58, height: 38)
                    .overlay(alignment: .top) {
                        Capsule().fill(.black.opacity(0.25)).frame(width: 40, height: 3).padding(.top, 5)
                    }
            }
            .frame(height: 80, alignment: .bottom)

            Text(holding ? "Hold on…" : "Keep pulling")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: holding)
        .onChange(of: holding) { _, now in
            if now {
                withAnimation(.linear(duration: holdTime)) { fill = 1 }
            } else {
                withAnimation(.easeOut(duration: 0.15)) { fill = 0 }
            }
        }
    }
}

/// The corner itself, slid up from under the page.
private struct RecordCorner: View {
    let items: [DiscogsItem]

    @Environment(\.dismiss) private var dismiss
    @State private var openRelease: ReleaseRef?

    var body: some View {
        NavigationStack {
            ScrollView {
                StereoView(items: items) { openRelease = ReleaseRef(releaseId: $0.releaseId) }
                    .padding(.vertical, 12)
            }
            .crateBackground()
            .navigationTitle("You found the record corner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
        }
    }
}
