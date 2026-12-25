import SwiftUI
import CatalogCore

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var store
    @State private var changingToken = false
    @State private var changingGeminiKey = false
    @State private var folders: [DiscogsFolder] = []
    @State private var status: String?
    @State private var verifying = false

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    if settings.isConfigured && !changingToken {
                        HStack {
                            Text("Connected as @\(settings.username)")
                            Spacer()
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.owned)
                        }
                        Button("Change token") { changingToken = true }
                    } else {
                        SecureField("Personal access token", text: $settings.discogsToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            Task { await verify() }
                        } label: {
                            HStack {
                                Text("Connect")
                                Spacer()
                                if verifying { ProgressView() }
                            }
                        }
                        .disabled(settings.discogsToken.isEmpty || verifying)
                        Link("Get a token from Discogs", destination: URL(string: "https://www.discogs.com/settings/developers")!)
                    }
                    if !folders.isEmpty {
                        Picker("Add records to", selection: $settings.defaultFolderId) {
                            ForEach(folders.filter { $0.id != 0 }) { Text("\($0.name) (\($0.count))").tag($0.id) }
                        }
                    }
                    if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Your Discogs")
                } footer: {
                    if !settings.isConfigured || changingToken {
                        Text("On discogs.com go to Settings → Developers → Generate new token, then paste it here. Records are added to the account that owns the token.")
                    }
                }

                Section {
                    HStack {
                        Text(store.statusLine).font(.subheadline)
                        Spacer()
                        if store.syncing { ProgressView() }
                    }
                    if store.syncing, !store.progress.isEmpty {
                        Text(store.progress).font(.caption).foregroundStyle(.secondary)
                    }
                    Button(store.isEmpty ? "Download my collection" : "Refresh now") {
                        Task { await store.sync(settings) }
                    }
                    .disabled(!settings.isConfigured || store.syncing)
                } header: {
                    Text("Collection on this phone")
                } footer: {
                    Text("A copy of your collection and wantlist is kept on the phone so checks work in shops with no signal. It refreshes itself twice a day.")
                }

                Section {
                    Toggle("Use Apple Intelligence", isOn: $settings.useAppleIntelligence)
                    if settings.useAppleIntelligence, let reason = AppleIntelligence.unavailableReason {
                        Label(reason, systemImage: "exclamationmark.circle")
                            .font(.footnote).foregroundStyle(Theme.wanted)
                    }
                } header: {
                    Text("Smarter reading (free)")
                } footer: {
                    Text("Uses the AI built into the iPhone to make sense of messy cover text when Gemini isn't available, and to suggest picks from a shelf based on what you collect. Free, private and works with no signal.")
                }

                Section {
                    // With a key in, the hidden field read as an empty row: show it's on, like Discogs.
                    if settings.geminiReady && !changingGeminiKey {
                        Label("Gemini is on", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.owned)
                        Button("Change key") { changingGeminiKey = true }
                    } else {
                        SecureField("Gemini API key", text: $settings.geminiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { changingGeminiKey = false }
                        Link("Get a free Gemini key", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    }
                } header: {
                    Text("Gemini (free, recommended)")
                } footer: {
                    Text("Gemini reads every photo first, far better than the phone alone (Chinese, Japanese and Korean too). With no signal or once its daily limit is used, the phone takes over. Make the key at Google AI Studio without billing so it can never charge. Google may use what's sent to improve its products. The key stays in this phone's Keychain.")
                }

                Section {
                    Toggle("Ask Claude when stuck", isOn: $settings.useClaude)
                    if settings.useClaude {
                        SecureField("Claude API key", text: $settings.anthropicKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Link("Get a Claude API key", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                    }
                } header: {
                    Text("Claude (optional, paid)")
                } footer: {
                    Text("Not needed. With a key, Claude is the last resort, after Gemini and Apple Intelligence. About a tenth of a cent each time, paid to Anthropic. The key stays in this phone's Keychain.")
                }

                Section {
                    LabeledContent("App", value: "Christine's Crate")
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("Record data from Discogs. Not affiliated with Discogs.").font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text("About")
                }
            }
            .crateBackground()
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
            changingToken = false
            await loadFolders()
            if store.isEmpty { await store.sync(settings) }
        } catch {
            settings.username = ""
            status = error.localizedDescription
        }
    }

    private func loadFolders() async {
        folders = (try? await settings.discogs().folders(username: settings.username)) ?? []
    }
}
