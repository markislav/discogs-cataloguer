import SwiftUI
import CatalogCore

/// Stand-in cover when Discogs has no image: the artist's initials on a warm colour picked from
/// the title, with a record peeking out, so a list never shows grey boxes.
struct SleeveArt: View {
    let title: String
    var size: CGFloat = 56

    static let palette: [Color] = [
        Color(red: 1.00, green: 0.31, blue: 0.64),   // neon pink
        Color(red: 0.25, green: 0.88, blue: 0.91),   // cyan
        Color(red: 1.00, green: 0.82, blue: 0.25),   // yellow
        Color(red: 0.49, green: 0.88, blue: 0.71),   // mint
        Color(red: 0.72, green: 0.58, blue: 0.98),   // lavender
        Color(red: 1.00, green: 0.55, blue: 0.42),   // coral
    ]

    var body: some View {
        let colour = Self.palette[Self.stableHash(title) % Self.palette.count]
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(colors: [colour, colour.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(Color.black.opacity(0.75))
                .overlay(Circle().fill(colour.opacity(0.9)).frame(width: size * 0.22))
                .frame(width: size * 0.7)
                .offset(x: size * 0.28, y: size * 0.28)
            Text(Self.initials(title))
                .font(.system(size: size * 0.34, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(size * 0.1)
        }
        .frame(width: size, height: size)
        .clipped()
        .accessibilityHidden(true)
    }

    /// Initials of the artist ("Alanis Morissette – …" → "AM").
    static func initials(_ title: String) -> String {
        let artist = DisplayName.clean(title).components(separatedBy: " – ").first?
            .components(separatedBy: " - ").first ?? title
        let letters = artist.split(separator: " ").filter { $0.first?.isLetter == true }.prefix(2).compactMap(\.first)
        return letters.isEmpty ? "♪" : String(letters).uppercased()
    }

    /// The same colour every launch (Swift's own hashing changes per run).
    static func stableHash(_ s: String) -> Int {
        s.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
    }
}

/// A cover from Discogs, saved on the phone after the first load, with generated art until then.
struct CoverImage: View {
    let url: URL?
    let title: String
    var size: CGFloat = 56
    var cornerRadius: CGFloat = 6
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                SleeveArt(title: title, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .task(id: url) {
            guard let url else { return }
            image = await CoverCache.shared.image(for: url)
        }
    }
}
