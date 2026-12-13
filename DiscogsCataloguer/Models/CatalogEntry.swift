import Foundation
import SwiftData

/// Local log of items this app has added to Discogs.
@Model
final class CatalogEntry {
    var releaseId: Int
    var title: String
    var artists: String
    var labelLine: String
    var formatLine: String
    var country: String
    var year: Int?
    var thumbURL: String?
    var folderName: String
    var instanceId: Int
    var confidence: String
    var addedAt: Date

    init(release: ReleaseSummaryLite, folderName: String, instanceId: Int, confidence: String) {
        self.releaseId = release.id
        self.title = release.title
        self.artists = release.artists
        self.labelLine = release.labelLine
        self.formatLine = release.formatLine
        self.country = release.country
        self.year = release.year
        self.thumbURL = release.thumbURL
        self.folderName = folderName
        self.instanceId = instanceId
        self.confidence = confidence
        self.addedAt = .now
    }

    var webURL: URL { URL(string: "https://www.discogs.com/release/\(releaseId)")! }
}

/// Plain values copied out of CatalogCore.ReleaseSummary (keeps SwiftData free of package types).
struct ReleaseSummaryLite {
    let id: Int
    let title: String
    let artists: String
    let labelLine: String
    let formatLine: String
    let country: String
    let year: Int?
    let thumbURL: String?
}
