import SwiftUI
import CatalogCore

/// Which photo to open full screen.
struct PhotoViewerRequest: Identifiable {
    let id = UUID()
    let images: [UIImage]
    let start: Int
    /// An item to outline on the starting photo (Vision-style coordinates, origin bottom left).
    var highlight: Box? = nil
}

/// Full-screen photos: swipe between them, pinch or double-tap to zoom, drag to look around.
struct PhotoViewer: View {
    let request: PhotoViewerRequest
    @State private var index: Int
    @State private var zoomed = false
    /// How far she's dragged the photo down; past a point, letting go closes it.
    @State private var pull: CGFloat = 0
    @Environment(\.dismiss) private var dismiss

    init(request: PhotoViewerRequest) {
        self.request = request
        _index = State(initialValue: request.start)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(1 - min(0.6, Double(pull) / 400)).ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(request.images.indices, id: \.self) { i in
                    ZoomableImage(image: request.images[i], box: i == request.start ? request.highlight : nil,
                                  zoomed: $zoomed).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: request.images.count > 1 ? .automatic : .never))
            .ignoresSafeArea()
            .offset(y: pull)
            .scaleEffect(1 - min(0.15, pull / 1500))
            // Drag down to close, like Photos. Sideways still swipes between photos; zoomed in, a
            // drag pans instead.
            .simultaneousGesture(
                DragGesture(minimumDistance: 15)
                    .onChanged { v in
                        guard !zoomed, v.translation.height > 0,
                              abs(v.translation.height) > abs(v.translation.width) * 1.2 else { return }
                        pull = v.translation.height
                    }
                    .onEnded { v in
                        if pull > 110 || (pull > 40 && v.predictedEndTranslation.height > 300) {
                            dismiss()
                        } else {
                            withAnimation(.spring(duration: 0.3)) { pull = 0 }
                        }
                    }
            )

            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 32))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.5))
            }
            .padding()
            .accessibilityLabel("Close")
        }
        .statusBarHidden()
    }
}

private struct ZoomableImage: View {
    let image: UIImage
    var box: Box? = nil
    @Binding var zoomed: Bool
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .overlay {
                if let box {
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Theme.accent, lineWidth: 3)
                            .shadow(color: Theme.accent.opacity(0.8), radius: 6)
                            .frame(width: box.width * geo.size.width + 8, height: box.height * geo.size.height + 8)
                            .position(x: box.midX * geo.size.width, y: (1 - box.midY) * geo.size.height)
                    }
                    .allowsHitTesting(false)
                }
            }
            .scaleEffect(scale)
            .offset(offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                MagnifyGesture()
                    .onChanged { scale = min(6, max(1, lastScale * $0.magnification)) }
                    .onEnded { _ in
                        lastScale = scale
                        if scale == 1 { reset() }
                        zoomed = scale > 1
                    }
            )
            // Dragging only pans when zoomed in; otherwise it swipes to the next photo.
            .simultaneousGesture(
                DragGesture()
                    .onChanged { v in
                        offset = CGSize(width: lastOffset.width + v.translation.width,
                                        height: lastOffset.height + v.translation.height)
                    }
                    .onEnded { _ in lastOffset = offset },
                including: scale > 1 ? .all : .none
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(duration: 0.3)) {
                    if scale > 1 { reset() } else { scale = 2.5; lastScale = 2.5 }
                    zoomed = scale > 1
                }
            }
    }

    private func reset() {
        scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero
    }
}
