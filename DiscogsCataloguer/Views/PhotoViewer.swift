import SwiftUI

/// Which photo to open full screen.
struct PhotoViewerRequest: Identifiable {
    let id = UUID()
    let images: [UIImage]
    let start: Int
}

/// Full-screen photos: swipe between them, pinch or double-tap to zoom, drag to look around.
struct PhotoViewer: View {
    let request: PhotoViewerRequest
    @State private var index: Int
    @Environment(\.dismiss) private var dismiss

    init(request: PhotoViewerRequest) {
        self.request = request
        _index = State(initialValue: request.start)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(request.images.indices, id: \.self) { i in
                    ZoomableImage(image: request.images[i]).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: request.images.count > 1 ? .automatic : .never))
            .ignoresSafeArea()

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
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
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
                }
            }
    }

    private func reset() {
        scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero
    }
}
