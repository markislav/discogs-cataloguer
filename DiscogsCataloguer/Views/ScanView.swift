import SwiftUI
import CatalogCore

struct ScanView: View {
    @Environment(AppSettings.self) private var settings
    @State private var photos: [CapturedPhoto] = []
    @State private var format: MediaFormat = .auto
    @State private var captureRequest: String?
    @State private var session: IdentifyViewModel?
    @State private var haulRequest: String?
    @State private var haul: HaulSession?

    var body: some View {
        NavigationStack {
            Form {
                if !settings.isConfigured {
                    Section {
                        Label("Connect your Discogs account in Settings first.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    Button { haulRequest = "Haul" } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.grid.3x3.fill").font(.title2).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Add a haul").font(.headline)
                                Text("Lay everything flat, face down so the barcodes show, with gaps between items. One photo from directly above.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!settings.isConfigured)
                } header: {
                    Text("Several items")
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
                    Text("A sharp barcode or back cover is usually enough, and is read free on your phone. Label and runout shots help pin down the exact pressing.")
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
            .navigationTitle("Catalogue")
            .toolbar {
                if !photos.isEmpty {
                    Button("Clear", role: .destructive) { reset() }
                }
            }
            .photoSourcePicker(request: $captureRequest) { photos.append($0) }
            .photoSourcePicker(request: $haulRequest) { haul = HaulSession(photo: $0) }
            .navigationDestination(item: $haul) { session in
                HaulView(session: session, onFinished: { haul = nil })
            }
            .navigationDestination(item: $session) { model in
                IdentifyView(model: model, onFinished: { reset() })
            }
        }
    }

    private func startIdentification() {
        let model = IdentifyViewModel(settings: settings)
        session = model
        model.start(photos: photos, format: format)
    }

    private func reset() {
        session = nil
        photos = []
        format = .auto
    }
}
