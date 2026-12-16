import Foundation

/// Names as she'd write them: Discogs adds " (2)" to tell same-named artists apart.
public enum DisplayName {
    public static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\(\d+\)(?=$|\s*[-–,&/]|\s)"#, with: "", options: .regularExpression)
            // Discogs marks a name spelled differently on the release with "*" ("鄭秀文*").
            .replacingOccurrences(of: #"\*(?=$|\s*[-–,&/]|\s)"#, with: "", options: .regularExpression)
    }
}

extension Candidate {
    /// "Alice Cooper – Trash", without Discogs' "(2)".
    public var displayTitle: String { DisplayName.clean(title).replacingOccurrences(of: " - ", with: " – ") }
}

extension DiscogsItem {
    public var displayArtist: String { DisplayName.clean(artist) }
    public var displayTitle: String { "\(displayArtist) – \(title)" }
}
