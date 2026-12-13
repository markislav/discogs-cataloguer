import Foundation
import Observation
import CatalogCore

@Observable
final class AppSettings {
    var anthropicKey: String { didSet { Keychain.set(anthropicKey, for: "anthropic") } }
    var discogsToken: String { didSet { Keychain.set(discogsToken, for: "discogs"); if oldValue != discogsToken { username = "" } } }
    var username: String { didSet { defaults.set(username, forKey: "discogsUsername") } }
    var defaultFolderId: Int { didSet { defaults.set(defaultFolderId, forKey: "defaultFolderId") } }
    /// Use one Claude read (~0.1¢) when the free barcode/text pass can't find the item.
    var useClaude: Bool { didSet { defaults.set(useClaude, forKey: "useClaude") } }

    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        anthropicKey = Keychain.get("anthropic")
        discogsToken = Keychain.get("discogs")
        username = UserDefaults.standard.string(forKey: "discogsUsername") ?? ""
        let folder = UserDefaults.standard.integer(forKey: "defaultFolderId")
        defaultFolderId = folder == 0 ? 1 : folder
        useClaude = UserDefaults.standard.object(forKey: "useClaude") as? Bool ?? true
    }

    /// Only Discogs is required; Claude is an optional fallback.
    var isConfigured: Bool { !discogsToken.isEmpty && !username.isEmpty }

    /// Nil when Claude is switched off or has no key: identification is then entirely free.
    func photoReader() -> PhotoReading? {
        guard useClaude, !anthropicKey.isEmpty else { return nil }
        return ClaudePhotoReader(client: AnthropicClient(apiKey: anthropicKey))
    }
    func discogs() -> DiscogsClient { DiscogsClient(token: discogsToken, userAgent: "DiscogsCataloguer/1.0 (iOS)") }
}
