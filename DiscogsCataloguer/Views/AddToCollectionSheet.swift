import SwiftUI
import SwiftData
import CatalogCore

/// Sheet wrapper used by the Add tab.
struct AddToCollectionSheet: View {
    let model: IdentifyViewModel
    let summary: ReleaseSummary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AddToCollectionForm(settings: model.settings, discogs: model.discogs, summary: summary,
                                ownedCopies: model.ownedCopies, source: model.usedAI ? "photo read" : "free") { folder in
                model.markAdded(summary, folder: folder)
                dismiss()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// Choose a folder, optionally set condition/notes fields, then add the release to Discogs.
struct AddToCollectionForm: View {
    let settings: AppSettings
    let discogs: DiscogsClient
    let summary: ReleaseSummary
    let ownedCopies: Int
    let source: String
    var onAdded: (String) -> Void

    @Environment(\.modelContext) private var context
    @Environment(LibraryStore.self) private var library
    @State private var folders: [DiscogsFolder] = []
    @State private var fields: [DiscogsField] = []
    @State private var folderId = 1
    @State private var values: [Int: String] = [:]
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                ReleaseHeader(release: summary)
                if ownedCopies > 0 {
                    Label(ownedCopies == 1 ? "You already have this pressing. Add another copy?"
                                           : "You already have \(ownedCopies) copies of this pressing. Add another?",
                          systemImage: "exclamationmark.circle")
                        .foregroundStyle(Theme.wanted)
                }
            }

            Section("Folder") {
                if loading {
                    ProgressView()
                } else {
                    Picker("Folder", selection: $folderId) {
                        ForEach(folders.filter { $0.id != 0 }) { Text($0.name).tag($0.id) }
                    }
                }
            }

            if !fields.isEmpty {
                Section("Condition and notes (optional)") {
                    ForEach(fields) { field in
                        if field.type == "dropdown" {
                            Picker(field.name, selection: binding(field.id)) {
                                Text("Not set").tag("")
                                ForEach(field.options, id: \.self) { Text($0).tag($0) }
                            }
                        } else {
                            TextField(field.name, text: binding(field.id), axis: .vertical)
                        }
                    }
                }
            }

            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
        }
        .crateBackground()
        .navigationTitle("Add to collection")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() } else {
                    Button("Add") { Task { await add() } }.disabled(loading)
                }
            }
        }
        .task { await load() }
    }

    private func binding(_ id: Int) -> Binding<String> {
        Binding(get: { values[id] ?? "" }, set: { values[id] = $0 })
    }

    private func load() async {
        let user = settings.username
        folderId = settings.defaultFolderId
        do {
            async let f = discogs.folders(username: user)
            async let fl = discogs.fields(username: user)
            folders = try await f
            fields = (try? await fl) ?? []
            if !folders.contains(where: { $0.id == folderId }) { folderId = 1 }
        } catch {
            self.error = error.localizedDescription
            folders = [DiscogsFolder(id: 1, name: "Uncategorized", count: 0)]
        }
        loading = false
    }

    private func add() async {
        saving = true
        error = nil
        defer { saving = false }
        let user = settings.username
        do {
            let instance = try await discogs.addToCollection(username: user, folderId: folderId, releaseId: summary.id)
            var fieldErrors: [String] = []
            for (fieldId, value) in values where !value.trimmingCharacters(in: .whitespaces).isEmpty {
                do {
                    try await discogs.setField(username: user, folderId: folderId, releaseId: summary.id,
                                               instanceId: instance, fieldId: fieldId, value: value)
                } catch {
                    fieldErrors.append(fields.first { $0.id == fieldId }?.name ?? "field \(fieldId)")
                }
            }
            let folderName = folders.first { $0.id == folderId }?.name ?? "Uncategorized"
            context.insert(CatalogEntry(release: summary.lite, folderName: folderName, instanceId: instance, confidence: source))
            settings.defaultFolderId = folderId
            library.recordAdded(summary)
            onAdded(folderName + (fieldErrors.isEmpty ? "" : " (couldn't set: \(fieldErrors.joined(separator: ", ")))"))
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension ReleaseSummary {
    var lite: ReleaseSummaryLite {
        ReleaseSummaryLite(id: id, title: title, artists: artists,
                           labelLine: labels.joined(separator: "; "),
                           formatLine: formats.joined(separator: "; "),
                           country: country ?? "", year: year,
                           thumbURL: (thumbURL ?? coverURL)?.absoluteString)
    }
}
