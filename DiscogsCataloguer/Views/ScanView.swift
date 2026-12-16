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
    @State private var showMoreShots = false

    private let mainShots: [ShotKind] = [.front, .back, .barcode]
    private var extraShots: [ShotKind] { ShotKind.allCases.filter { !mainShots.contains($0) } }

    private func shotRow(_ shot: ShotKind) -> some View {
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
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.owned)
                        .accessibilityLabel("\(count) taken")
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !settings.isConfigured {
                    Section {
                        Label("Connect Discogs in Settings first", systemImage: "link")
                            .foregroundStyle(Theme.accent)
                    }
                }

                Section {
                    Button { haulRequest = "Haul" } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "square.grid.3x3.fill").font(.title).foregroundStyle(.tint).frame(width: 36)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Add a haul").font(.headline).foregroundStyle(.primary)
                                Text("Lay it all out and take one photo from above. Barcodes up where they have them, covers up for older records.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .disabled(!settings.isConfigured)
                }

                Section {
                    Picker("Format", selection: $format) {
                        ForEach(MediaFormat.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    if !photos.isEmpty { PhotoStrip(photos: $photos) }
                    ForEach(mainShots) { shotRow($0) }
                    DisclosureGroup("More detail (optional)", isExpanded: $showMoreShots) {
                        ForEach(extraShots) { shotRow($0) }
                    }
                } header: {
                    Text("One record, exact pressing")
                } footer: {
                    Text("A sharp barcode or back cover is usually enough. Label and runout photos help tell similar pressings apart.")
                }

                Section {
                    Button {
                        startIdentification()
                    } label: {
                        Label("Find it", systemImage: "sparkle.magnifyingglass")
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                    }
                    .disabled(photos.isEmpty || !settings.isConfigured)
                }
            }
            .crateBackground()
            .navigationTitle("Add to collection")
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
