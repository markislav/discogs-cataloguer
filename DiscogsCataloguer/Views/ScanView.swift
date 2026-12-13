import SwiftUI
import CatalogCore

struct ScanView: View {
    @Environment(AppSettings.self) private var settings
    @State private var photos: [CapturedPhoto] = []
    @State private var format: MediaFormat = .auto
    @State private var notes = ""
    @State private var captureRequest: String?
    @State private var session: IdentifyViewModel?

    var body: some View {
        NavigationStack {
            Form {
                if !settings.isConfigured {
                    Section {
                        Label("Add your Claude API key and Discogs token in Settings first.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    Picker("Format", selection: $format) {
                        ForEach(MediaFormat.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    if !photos.isEmpty { PhotoStrip(photos: $photos) }
                    ForEach(ShotKind.allCases) { shot in
                        Button {
                            captureRequest = shot.rawValue
                        } label: {
                            HStack {
                                Image(systemName: shot.systemImage).frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(shot.rawValue).foregroundStyle(.primary)
                                    Text(shot.tip).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                let count = photos.filter { $0.label == shot.rawValue }.count
                                if count > 0 {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                        .accessibilityLabel("\(count) taken")
                                }
                            }
                        }
                    }
                } header: {
                    Text("Photos")
                } footer: {
                    Text("Front and back are usually enough to find the release; label, runout and barcode shots pin down the exact pressing.")
                }

                Section("Anything you already know (optional)") {
                    TextField("e.g. bought in Japan, red vinyl, has obi", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                }

                Section {
                    Button {
                        startIdentification()
                    } label: {
                        Label("Identify", systemImage: "sparkle.magnifyingglass")
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                    }
                    .disabled(photos.isEmpty || !settings.isConfigured)
                }
            }
            .navigationTitle("Catalogue an item")
            .toolbar {
                if !photos.isEmpty {
                    Button("Clear", role: .destructive) { reset() }
                }
            }
            .photoSourcePicker(request: $captureRequest) { photos.append($0) }
            .navigationDestination(item: $session) { model in
                IdentifyView(model: model, onFinished: { reset() })
            }
        }
    }

    private func startIdentification() {
        let model = IdentifyViewModel(settings: settings)
        session = model
        let snapshot = photos, fmt = format, text = notes
        Task { await model.start(photos: snapshot, format: fmt, notes: text) }
    }

    private func reset() {
        session = nil
        photos = []
        notes = ""
        format = .auto
    }
}
