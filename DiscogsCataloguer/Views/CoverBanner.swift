import SwiftUI
import CryptoKit
import CatalogCore

/// A slow, endless strip of her most recent covers across the top of the Check page.
/// Not tappable; it just shows the collection is loaded (and makes the app feel like hers).
struct CoverBanner: View {
    let items: [DiscogsItem]
    var caption: String = ""

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    static let size: CGFloat = 72
    static let spacing: CGFloat = 8
    /// Points per second: slow enough to glance at, not a ticker.
    static let speed: Double = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if reduceMotion {
                // Still row (scrollable by hand) when the phone asks for less motion.
                ScrollView(.horizontal, showsIndicators: false) { row(items) }
            } else {
                let width = Double(items.count) * Double(Self.size + Self.spacing)
                TimelineView(.animation(paused: scenePhase != .active)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let offset = width > 0 ? (t * Self.speed).truncatingRemainder(dividingBy: width) : 0
                    // Two copies side by side so the loop is seamless. In an overlay, so the long
                    // row never widens the page (it only fills the screen's width).
                    Color.clear.overlay(alignment: .leading) {
                        row(items + items)
                            .fixedSize()
                            .offset(x: -offset)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: Self.size)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                             .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
            }
            if !caption.isEmpty {
                Text(caption).font(.caption).foregroundStyle(.secondary).padding(.horizontal)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption.isEmpty ? "Your most recent covers" : caption)
        .task(id: items.map(\.releaseId)) {
            // Save them all on the phone now, so the banner works in a shop with no signal.
            for item in items {
                if let url = item.thumb.flatMap(URL.init(string:)) { _ = await CoverCache.shared.image(for: url) }
            }
        }
    }

    private func row(_ list: [DiscogsItem]) -> some View {
        HStack(spacing: Self.spacing) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, item in
                CoverThumb(url: item.thumb.flatMap(URL.init(string:)), size: Self.size)
            }
        }
    }
}

struct CoverThumb: View {
    let url: URL?
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(.background.secondary)
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else {
                Image(systemName: "music.note").foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
        .task(id: url) {
            guard let url else { return }
            let loaded = await CoverCache.shared.image(for: url)
            withAnimation(.easeIn(duration: 0.2)) { image = loaded }
        }
    }
}

/// Cover thumbnails kept in memory and on disk (Caches), fetched once.
actor CoverCache {
    static let shared = CoverCache()

    private let directory: URL
    private var memory: [URL: UIImage] = [:]
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func image(for url: URL) async -> UIImage? {
        if let hit = memory[url] { return hit }
        if let task = inFlight[url] { return await task.value }
        let file = directory.appendingPathComponent(Self.fileName(url))
        let task = Task<UIImage?, Never> {
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) { return image }
            var request = URLRequest(url: url)
            request.setValue("DiscogsCataloguer/1.0", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let image = UIImage(data: data) else { return nil }
            try? data.write(to: file, options: .atomic)
            return image
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image {
            if memory.count > 300 { memory.removeAll() }
            memory[url] = image
        }
        return image
    }

    private static func fileName(_ url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined() + ".img"
    }
}
