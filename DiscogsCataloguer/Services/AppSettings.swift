import Foundation
import Observation
import CatalogCore

@Observable
final class AppSettings {
    var anthropicKey: String { didSet { Keychain.set(anthropicKey, for: "anthropic") } }
    var discogsToken: String { didSet { Keychain.set(discogsToken, for: "discogs"); if oldValue != discogsToken { username = "" } } }
    var username: String { didSet { defaults.set(username, forKey: "discogsUsername") } }
    var defaultFolderId: Int { didSet { defaults.set(defaultFolderId, forKey: "defaultFolderId") } }
    var model: String { didSet { defaults.set(model, forKey: "claudeModel") } }

    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        anthropicKey = Keychain.get("anthropic")
        discogsToken = Keychain.get("discogs")
        username = UserDefaults.standard.string(forKey: "discogsUsername") ?? ""
        let folder = UserDefaults.standard.integer(forKey: "defaultFolderId")
        defaultFolderId = folder == 0 ? 1 : folder
        model = UserDefaults.standard.string(forKey: "claudeModel") ?? AnthropicClient.defaultModel
    }

    var isConfigured: Bool { !anthropicKey.isEmpty && !discogsToken.isEmpty && !username.isEmpty }

    func claude() -> AnthropicClient { AnthropicClient(apiKey: anthropicKey, model: model) }
    func discogs() -> DiscogsClient { DiscogsClient(token: discogsToken, userAgent: "DiscogsCataloguer/1.0 (iOS)") }
}
