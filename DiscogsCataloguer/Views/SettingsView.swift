import SwiftUI
import CatalogCore

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var folders: [DiscogsFolder] = []
    @State private var status: String?
    @State private var verifying = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    SecureField("Personal access token", text: $settings.discogsToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await verify() }
                    } label: {
                        HStack {
                            Text(settings.username.isEmpty ? "Connect account" : "Signed in as \(settings.username)")
                            Spacer()
                            if verifying { ProgressView() }
                            else if !settings.username.isEmpty { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                        }
                    }
                    .disabled(settings.discogsToken.isEmpty || verifying)
                    if !folders.isEmpty {
                        Picker("Default folder", selection: $settings.defaultFolderId) {
                            ForEach(folders.filter { $0.id != 0 }) { Text("\($0.name) (\($0.count))").tag($0.id) }
                        }
                    }
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Discogs")
                } footer: {
                    Text("Create a token at discogs.com → Settings → Developers → Generate new token. Items are added to the account that owns the token.")
                }

                Section {
                    SecureField("API key", text: $settings.anthropicKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Model", text: $settings.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                } header: {
                    Text("Claude")
                } footer: {
                    Text("Photos are sent to the Claude API to read the item. Create a key in the Claude Console (Settings → API keys). Keys are stored in the iOS Keychain on this device only.")
                }

                Section {
                    Link("Get a Discogs token", destination: URL(string: "https://www.discogs.com/settings/developers")!)
                    Link("Get a Claude API key", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                }
            }
            .navigationTitle("Settings")
            .task { if !settings.username.isEmpty { await loadFolders() } }
        }
    }

    private func verify() async {
        verifying = true
        defer { verifying = false }
        do {
            settings.username = try await settings.discogs().identity()
            status = nil
            await loadFolders()
        } catch {
            settings.username = ""
            status = error.localizedDescription
        }
    }

    private func loadFolders() async {
        folders = (try? await settings.discogs().folders(username: settings.username)) ?? []
    }
}
