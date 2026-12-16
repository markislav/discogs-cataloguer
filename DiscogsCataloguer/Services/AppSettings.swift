import Foundation
import Observation
import CatalogCore

@Observable
final class AppSettings {
    var anthropicKey: String { didSet { Keychain.set(anthropicKey, for: "anthropic") } }
    /// Free Gemini API key (Google AI Studio, no billing): reads the photos when the phone can't.
    var geminiKey: String { didSet { Keychain.set(geminiKey, for: "gemini") } }
    var discogsToken: String { didSet { Keychain.set(discogsToken, for: "discogs"); if oldValue != discogsToken { username = "" } } }
    var username: String { didSet { defaults.set(username, forKey: "discogsUsername") } }
    var defaultFolderId: Int { didSet { defaults.set(defaultFolderId, forKey: "defaultFolderId") } }
    /// Use one Claude read (~0.1¢) when the free barcode/text pass can't find the item.
    var useClaude: Bool { didSet { defaults.set(useClaude, forKey: "useClaude") } }
    /// Use Apple's free on-device model (Apple Intelligence) to tidy cover text and suggest picks.
    var useAppleIntelligence: Bool { didSet { defaults.set(useAppleIntelligence, forKey: "useAppleIntelligence") } }

    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        anthropicKey = Keychain.get("anthropic")
        geminiKey = Keychain.get("gemini")
        discogsToken = Keychain.get("discogs")
        username = UserDefaults.standard.string(forKey: "discogsUsername") ?? ""
        let folder = UserDefaults.standard.integer(forKey: "defaultFolderId")
        defaultFolderId = folder == 0 ? 1 : folder
        useClaude = UserDefaults.standard.object(forKey: "useClaude") as? Bool ?? true
        useAppleIntelligence = UserDefaults.standard.object(forKey: "useAppleIntelligence") as? Bool ?? true
    }

    /// Only Discogs is required; Claude is an optional fallback.
    var isConfigured: Bool { !discogsToken.isEmpty && !username.isEmpty }

    var claudeReady: Bool { useClaude && !anthropicKey.isEmpty }
    var appleReady: Bool { useAppleIntelligence && AppleIntelligence.isAvailable }

    var geminiReady: Bool { !geminiKey.trimmingCharacters(in: .whitespaces).isEmpty }

    private func gemini() -> GeminiClient { GeminiClient(apiKey: geminiKey.trimmingCharacters(in: .whitespaces)) }

    /// Who helps identify one item, in this order: Gemini (free, sees the photos), Apple Intelligence
    /// (free, on the phone, works on the phone's text), then Claude (paid, sees the photos).
    func photoReaders() -> [PhotoReading] {
        var readers: [PhotoReading] = []
        if geminiReady { readers.append(GeminiPhotoReader(client: gemini())) }
        if appleReady { readers.append(AppleTextReader()) }
        if claudeReady { readers.append(ClaudePhotoReader(client: AnthropicClient(apiKey: anthropicKey))) }
        return readers
    }

    /// Gemini listing every item in a shelf or haul photo, when set up.
    func seenItemsReader() -> SeenItems? { geminiReady ? SeenItems(client: gemini()) : nil }

    /// For one-item checks on the Check tab: Apple Intelligence tidies the cover text (free, works offline).
    func coverReader() -> ItemCheck.CoverReader? {
        guard appleReady else { return nil }
        return { text in await AppleIntelligence.coverFacts(text) }
    }

    enum PickHelper { case claude, apple }
    /// Who suggests shelf picks beyond the on-phone scoring.
    var pickHelper: PickHelper? { claudeReady ? .claude : (appleReady ? .apple : nil) }
    func discogs() -> DiscogsClient { DiscogsClient(token: discogsToken, userAgent: "DiscogsCataloguer/1.0 (iOS)") }
}
