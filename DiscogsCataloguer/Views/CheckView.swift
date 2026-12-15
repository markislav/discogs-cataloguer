import SwiftUI
import VisionKit
import CatalogCore

/// In-store check: "do we already have this?" Works from a live barcode scan (needs signal)
/// or a photo of a stack of spines (works offline). Both are free.
struct CheckView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var store
    @State private var showScanner = false
    @State private var captureRequest: String?
    @State private var stackPhoto: CapturedPhoto?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.statusLine).font(.subheadline)
                        if store.syncing { Text(store.progress).font(.caption).foregroundStyle(.secondary) }
                        if let error = store.lastError { Text(error).font(.caption).foregroundStyle(.red) }
                    }
                    Button {
                        Task { await store.sync(settings) }
                    } label: {
                        Label(store.isEmpty ? "Download my collection" : "Refresh now", systemImage: "arrow.clockwise")
                    }
                    .disabled(store.syncing || !settings.isConfigured)
                } footer: {
                    Text("Your collection and wantlist are kept on this phone, so the stack check works without signal.")
                }

                Section {
                    Button { showScanner = true } label: {
                        CheckOption(icon: "barcode.viewfinder", title: "Scan barcodes",
                                    detail: "Point at one or more barcodes. Exact answer, including other pressings you own. Needs signal.")
                    }
                    Button { captureRequest = "Stack of spines" } label: {
                        CheckOption(icon: "square.stack.3d.up", title: "Photo of a stack",
                                    detail: "Spines facing the camera, text readable. Matches artist and title against your collection. Works offline.")
                    }
                }
                .disabled(store.isEmpty)
            }
            .navigationTitle("Do we have it?")
            .fullScreenCover(isPresented: $showScanner) {
                BarcodeCheckView(index: store.index, discogs: settings.discogs())
            }
            .photoSourcePicker(request: $captureRequest) { stackPhoto = $0 }
            .navigationDestination(item: $stackPhoto) { photo in
                StackCheckView(photo: photo, index: store.index)
            }
        }
    }
}

private struct CheckOption: View {
    let icon: String, title: String, detail: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title).frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

extension CapturedPhoto: Hashable {
    static func == (a: CapturedPhoto, b: CapturedPhoto) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: - Ownership badge

struct OwnershipBadge: View {
    enum Style { case owned, ownAlbum, wanted, notOwned, unknown }
    let style: Style
    let text: String

    var body: some View {
        let (icon, color): (String, Color) = switch style {
        case .owned: ("checkmark.circle.fill", .green)
        case .ownAlbum: ("checkmark.circle", .teal)
        case .wanted: ("star.fill", .orange)
        case .notOwned: ("circle.dashed", .secondary)
        case .unknown: ("questionmark.circle", .secondary)
        }
        Label(text, systemImage: icon)
            .font(.subheadline.bold())
            .foregroundStyle(color)
    }
}

extension LibraryItem {
    var shortDescription: String {
        ([primaryFormat] + [year.map(String.init)].compactMap { $0 } + catnos.prefix(1)).joined(separator: " · ")
    }
}

// MARK: - Barcode scanning

@MainActor
@Observable
final class BarcodeCheckModel {
    struct Scan: Identifiable {
        enum State { case checking, done(Ownership, title: String, thumb: URL?), notOnDiscogs, failed(String) }
        let id = UUID()
        let code: String
        var state: State
    }

    private(set) var scans: [Scan] = []
    private var seen = Set<String>()
    let index: LibraryIndex
    let discogs: DiscogsClient

    init(index: LibraryIndex, discogs: DiscogsClient) { self.index = index; self.discogs = discogs }

    func found(_ raw: String) {
        let code = raw.filter(\.isNumber)
        guard code.count >= 8, !seen.contains(code) else { return }
        seen.insert(code)
        scans.insert(Scan(code: code, state: .checking), at: 0)
        Task {
            let state: Scan.State
            do {
                let candidates = try await discogs.searchCandidates(["barcode": code])
                if let first = candidates.first {
                    state = .done(index.ownership(of: candidates), title: first.title, thumb: first.thumbURL)
                } else {
                    state = .notOnDiscogs
                }
            } catch {
                state = .failed(error.localizedDescription)
            }
            if let i = scans.firstIndex(where: { $0.code == code }) { scans[i].state = state }
        }
    }
}

struct BarcodeCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: BarcodeCheckModel

    init(index: LibraryIndex, discogs: DiscogsClient) {
        _model = State(initialValue: BarcodeCheckModel(index: index, discogs: discogs))
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    LiveBarcodeScanner { model.found($0) }
                } else {
                    ContentUnavailableView("Live scanning isn't available",
                                           systemImage: "barcode.viewfinder",
                                           description: Text("Allow camera access in Settings, or use a photo of the stack instead."))
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.largeTitle)
                        .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.5))
                }
                .padding()
                .accessibilityLabel("Close")
            }
            .frame(maxHeight: .infinity)

            List(model.scans) { scan in
                ScanRow(scan: scan)
            }
            .listStyle(.plain)
            .frame(height: 280)
            .overlay {
                if model.scans.isEmpty {
                    Text("Point the camera at a barcode").foregroundStyle(.secondary)
                }
            }
        }
        .ignoresSafeArea(edges: .top)
    }
}

private struct ScanRow: View {
    let scan: BarcodeCheckModel.Scan

    var body: some View {
        HStack(spacing: 12) {
            switch scan.state {
            case .checking:
                ProgressView()
                Text("Checking \(scan.code)…").foregroundStyle(.secondary)
            case .notOnDiscogs:
                Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
                Text("\(scan.code) isn't on Discogs. Try the stack photo.").font(.subheadline)
            case .failed(let message):
                Image(systemName: "wifi.exclamationmark").foregroundStyle(.red)
                Text(message).font(.caption)
            case let .done(ownership, title, thumb):
                AsyncImage(url: thumb) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.15) }
                    .frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline).lineLimit(2)
                    switch ownership {
                    case .ownExact(let items):
                        OwnershipBadge(style: .owned, text: "Already have it")
                        Text(items.map(\.shortDescription).joined(separator: "; ")).font(.caption).foregroundStyle(.secondary)
                    case .ownAlbum(let items):
                        OwnershipBadge(style: .ownAlbum, text: "Have this album, different pressing")
                        Text("Yours: " + items.map(\.shortDescription).joined(separator: "; ")).font(.caption).foregroundStyle(.secondary)
                    case .wanted:
                        OwnershipBadge(style: .wanted, text: "On your wantlist!")
                    case .notOwned:
                        OwnershipBadge(style: .notOwned, text: "Not in your collection")
                    }
                }
            }
        }
    }
}

/// VisionKit live scanner, barcodes only.
struct LiveBarcodeScanner: UIViewControllerRepresentable {
    var onBarcode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
                                           qualityLevel: .balanced,
                                           recognizesMultipleItems: true,
                                           isHighFrameRateTrackingEnabled: false,
                                           isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        DispatchQueue.main.async { try? vc.startScanning() }
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
        vc.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onBarcode: onBarcode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onBarcode: (String) -> Void
        init(onBarcode: @escaping (String) -> Void) { self.onBarcode = onBarcode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue { onBarcode(payload) }
            }
        }
    }
}

// MARK: - Stack photo

struct StackCheckView: View {
    let photo: CapturedPhoto
    let index: LibraryIndex
    @State private var results: [SpineResult]?

    var body: some View {
        List {
            Section {
                Image(uiImage: photo.image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .listRowInsets(EdgeInsets())
            }
            if let results {
                let owned = results.filter { !$0.owned.isEmpty }
                let wanted = results.filter { $0.owned.isEmpty && !$0.wanted.isEmpty }
                let unknown = results.filter { $0.matches.isEmpty }

                if !wanted.isEmpty {
                    Section("On your wantlist") {
                        ForEach(wanted) { r in SpineRow(result: r, items: r.wanted, style: .wanted) }
                    }
                }
                Section(owned.isEmpty ? "Nothing here matches your collection" : "Already have (\(owned.count))") {
                    ForEach(owned) { r in SpineRow(result: r, items: r.owned, style: .owned) }
                }
                if !unknown.isEmpty {
                    Section {
                        ForEach(unknown) { r in
                            HStack {
                                Text(r.text).font(.subheadline)
                                Spacer()
                                Link(destination: Self.searchURL(r.text)) { Image(systemName: "magnifyingglass") }
                                    .accessibilityLabel("Search Discogs")
                            }
                        }
                    } header: {
                        Text("Read but not in your collection (\(unknown.count))")
                    } footer: {
                        Text("Spines the phone couldn't read clearly don't appear at all. If one is missing, take a closer photo or scan its barcode.")
                    }
                }
            } else {
                HStack { ProgressView(); Text("Reading spines…").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Stack check")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let lines = await ImageTools.spineLines(photo.image)
            results = index.checkSpines(lines)
        }
    }

    static func searchURL(_ text: String) -> URL {
        var c = URLComponents(string: "https://www.discogs.com/search/")!
        c.queryItems = [URLQueryItem(name: "q", value: text), URLQueryItem(name: "type", value: "all")]
        return c.url!
    }
}

private struct SpineRow: View {
    let result: SpineResult
    let items: [LibraryItem]
    let style: OwnershipBadge.Style

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let first = items.first {
                Text("\(first.artist) – \(first.title)").font(.subheadline.bold())
            }
            OwnershipBadge(style: style, text: style == .wanted ? "Wanted" : "In collection")
            Text(items.map(\.shortDescription).joined(separator: "; ")).font(.caption).foregroundStyle(.secondary)
            Text("Read: “\(result.text)”").font(.caption2).foregroundStyle(.tertiary)
        }
    }
}
