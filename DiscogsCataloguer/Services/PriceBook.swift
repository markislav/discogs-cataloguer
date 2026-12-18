import Foundation
import Observation
import CatalogCore

/// Discogs prices for records in a check, fetched quietly after the results are in and kept for a
/// week, so reopening a check (or meeting the same record again) costs no requests.
@MainActor @Observable
final class PriceBook {
    static let shared = PriceBook()

    private(set) var prices: [Int: MarketPrice] = [:]
    private static let key = "marketPrices"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Int: MarketPrice].self, from: data) {
            prices = saved.filter { $0.value.isFresh }
        }
    }

    /// "From $12 on Discogs · 8 for sale", or nil until it's been looked up.
    /// `guessed`: the year of the pressing priced, when the photo didn't say which pressing it is.
    func line(for releaseId: Int?, guessed: String? = nil) -> String? {
        guard let releaseId, let p = prices[releaseId] else { return nil }
        guard let lowest = p.lowest, p.forSale > 0 else {
            if let guessed, !guessed.isEmpty, guessed != "0" { return "The \(guessed) pressing: none for sale on Discogs" }
            return "None for sale on Discogs"
        }
        let amount = lowest.formatted(.currency(code: p.currency.isEmpty ? "USD" : p.currency)
            .precision(.fractionLength(lowest >= 10 ? 0 : 2)))
        if let guessed, !guessed.isEmpty, guessed != "0" {
            return "The \(guessed) pressing: from \(amount) on Discogs · \(p.forSale) for sale"
        }
        return "From \(amount) on Discogs · \(p.forSale) for sale"
    }

    /// Looks up, one at a time and in the order given, any release without a fresh price.
    /// Goes through the app's shared Discogs throttle, so it can't crowd out other lookups for long.
    func load(_ releaseIds: [Int], client: DiscogsClient) async {
        var seen = Set<Int>()
        for id in releaseIds where seen.insert(id).inserted {
            if Task.isCancelled { break }
            if prices[id]?.isFresh == true { continue }
            guard let price = try? await client.marketPrice(releaseId: id) else { continue }
            prices[id] = price
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(prices) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
