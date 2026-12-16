import Foundation
import UIKit
import CatalogCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device language model (Apple Intelligence, iOS 26 and later). Free, private and
/// works with no signal. It reads text only, so it works on what the phone has already read
/// off a cover or spine: tidying messy text into artist and title, and suggesting picks.
enum AppleIntelligence {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    /// Why it can't be used right now, in plain words (nil when it can).
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.deviceNotEligible):
                return "This iPhone doesn't support Apple Intelligence."
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Turn on Apple Intelligence in the iPhone's Settings app to use this."
            case .unavailable(.modelNotReady):
                return "Apple Intelligence is still getting ready on this phone. Try again later."
            default:
                return "Apple Intelligence isn't available right now."
            }
        }
        #endif
        return "Needs iOS 26 on an iPhone with Apple Intelligence."
    }

    /// Artist, title and catalogue number from the text on a cover. Nil when unavailable or unsure.
    static func coverFacts(_ text: String, format: MediaFormat = .auto) async -> ItemFacts? {
        let text = String(text.prefix(1500))      // the on-device model has a small context window
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let session = LanguageModelSession(instructions: """
                You read text that a phone recognised on a music or film item (CD, record, cassette or DVD) \
                and say which release it is. The text may have recognition errors, odd line breaks and \
                stylised lettering. Only use names that appear in the text; correct obvious misreadings. \
                Leave a field empty when it isn't in the text.
                """)
            var prompt = "Text read from the item, biggest lettering first:\n\(text)"
            if let f = format.discogsName { prompt += "\nThe item is a \(f)." }
            do {
                let guess = try await session.respond(to: prompt, generating: CoverGuess.self).content
                let facts = ItemFacts(artist: guess.artist.trimmed, title: guess.title.trimmed, label: guess.label.trimmed,
                                      catalogNumbers: guess.catalogNumber.trimmed.isEmpty ? [] : [guess.catalogNumber.trimmed],
                                      year: guess.year.trimmed.count == 4 ? guess.year.trimmed : "")
                return facts.artist.isEmpty && facts.title.isEmpty ? nil : facts
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    /// Spines on a shelf she'd probably like, given her collection. Ids not in `spines` are dropped.
    static func picks(profile: TasteProfile, spines: [(id: Int, text: String)]) async throws -> [ClaudeTastePicker.Pick] {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let shortlist = spines.prefix(60)
            let valid = Set(shortlist.map(\.id))
            let list = shortlist.map { "\($0.id): \($0.text.prefix(70))" }.joined(separator: "\n")
            let session = LanguageModelSession(instructions: """
                You help a record collector browsing a second-hand shop. You suggest items she would \
                enjoy, based on what she already collects. Only suggest artists and albums you know.
                """)
            let prompt = """
                Her collection:
                \(profile.summary())

                Albums found on the shelf ("id: artist - title"). She owns none of these.
                \(list)

                Pick up to 3 she would most likely enjoy. Only pick ids from the list, and only real albums you \
                know whose style really matches her most-collected styles. For each, give a reason of at most \
                12 words, speaking to her as "you", naming an artist from her collection, like \
                "Trip hop like your Portishead". Picking nothing is better than a weak pick.
                """
            let result = try await session.respond(to: prompt, generating: PickList.self).content
            var seen = Set<Int>()
            return result.picks
                .filter { valid.contains($0.spineId) && seen.insert($0.spineId).inserted && !$0.reason.trimmed.isEmpty }
                .prefix(3)
                .map { ClaudeTastePicker.Pick(spineId: $0.spineId, reason: $0.reason.trimmed) }
        }
        #endif
        return []
    }
}

/// Lets Apple Intelligence stand in for Claude's photo read: it reads the photos' text on the phone,
/// then tidies it into artist, title and catalogue number. Costs nothing.
struct AppleTextReader: PhotoReading {
    var name: String { "Apple Intelligence" }
    func read(_ photos: [PhotoInput], format: MediaFormat) async throws -> (ItemFacts, Double) {
        var lines: [String] = []
        for photo in photos {
            if let cg = UIImage(data: photo.jpeg)?.cgImage { lines += ImageTools.text(in: cg).prefix(25) }
        }
        let facts = await AppleIntelligence.coverFacts(lines.joined(separator: "\n"), format: format)
        return (facts ?? ItemFacts(), 0)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct CoverGuess {
    @Guide(description: "The performing artist or band, as printed. Empty if not in the text.")
    var artist: String
    @Guide(description: "The album or release title, as printed. Empty if not in the text.")
    var title: String
    @Guide(description: "The record label, if printed. Otherwise empty.")
    var label: String
    @Guide(description: "The catalogue number, such as 'CDP 7 46208 2' or 'SHVL 804', if printed. Otherwise empty.")
    var catalogNumber: String
    @Guide(description: "The four-digit release year, if printed. Otherwise empty.")
    var year: String
}

@available(iOS 26.0, *)
@Generable
struct PickList {
    @Guide(description: "Up to 5 picks, best first.")
    var picks: [ShelfPick]
}

@available(iOS 26.0, *)
@Generable
struct ShelfPick {
    @Guide(description: "The id of the spine from the list.")
    var spineId: Int
    @Guide(description: "Why she'd like it, at most 12 words, mentioning her collection.")
    var reason: String
}
#endif
