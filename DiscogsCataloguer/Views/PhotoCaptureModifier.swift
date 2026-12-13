import SwiftUI
import PhotosUI

/// Offers "Take photo" / "Choose from library" for a requested shot and returns UIImages.
struct PhotoSourcePicker: ViewModifier {
    @Binding var request: String?            // label of the shot being captured; nil = idle
    var onCapture: (CapturedPhoto) -> Void

    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var libraryItems: [PhotosPickerItem] = []
    @State private var pendingLabel = ""

    func body(content: Content) -> some View {
        content
            .confirmationDialog(request ?? "", isPresented: Binding(
                get: { request != nil },
                set: { if !$0 { request = nil } }
            ), titleVisibility: .visible) {
                Button("Take Photo") { pendingLabel = request ?? ""; request = nil; showCamera = true }
                Button("Choose from Library") { pendingLabel = request ?? ""; request = nil; showLibrary = true }
                Button("Cancel", role: .cancel) { request = nil }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in onCapture(CapturedPhoto(label: pendingLabel, image: image)) }
                    .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showLibrary, selection: $libraryItems, maxSelectionCount: 6, matching: .images)
            .onChange(of: libraryItems) { _, items in
                guard !items.isEmpty else { return }
                let label = pendingLabel
                libraryItems = []
                Task {
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                            onCapture(CapturedPhoto(label: label, image: image))
                        }
                    }
                }
            }
    }
}

extension View {
    func photoSourcePicker(request: Binding<String?>, onCapture: @escaping (CapturedPhoto) -> Void) -> some View {
        modifier(PhotoSourcePicker(request: request, onCapture: onCapture))
    }
}

/// Horizontal strip of captured photos with delete buttons.
struct PhotoStrip: View {
    @Binding var photos: [CapturedPhoto]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(photos) { photo in
                    VStack(alignment: .leading, spacing: 4) {
                        Image(uiImage: photo.image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    photos.removeAll { $0.id == photo.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.6))
                                        .font(.title3)
                                }
                                .padding(4)
                                .accessibilityLabel("Remove \(photo.label)")
                            }
                        Text(photo.label)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .frame(width: 96, alignment: .leading)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}
