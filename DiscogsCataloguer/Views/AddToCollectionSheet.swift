import SwiftUI
import SwiftData
import CatalogCore

/// Choose a folder, optionally set condition/notes fields, then add the release to Discogs.
struct AddToCollectionSheet: View {
    let model: IdentifyViewModel
    let summary: ReleaseSummary

    @Environment(\.dismiss) private var dismiss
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
        NavigationStack {
            Form {
                Section {
                    ReleaseHeader(release: summary)
                    if model.ownedCopies > 0 {
                        Label("You already have \(model.ownedCopies) cop\(model.ownedCopies == 1 ? "y" : "ies") of this release.",
                              systemImage: "exclamationmark.circle")
                            .foregroundStyle(.orange)
                    }
                    if !summary.identifiers.isEmpty {
                        DisclosureGroup("Barcode & runout details") {
                            ForEach(summary.identifiers, id: \.self) { Text($0).font(.caption.monospaced()) }
                        }
                    }
                    Link("Open on Discogs", destination: summary.webURL).font(.footnote)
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
                    Section("Details (optional)") {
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
            .navigationTitle("Add to collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button("Add") { Task { await add() } }.disabled(loading)
                    }
                }
            }
            .task { await load() }
        }
    }

    private func binding(_ id: Int) -> Binding<String> {
        Binding(get: { values[id] ?? "" }, set: { values[id] = $0 })
    }

    private func load() async {
        let user = model.settings.username
        folderId = model.settings.defaultFolderId
        do {
            async let f = model.discogs.folders(username: user)
            async let fl = model.discogs.fields(username: user)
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
        let user = model.settings.username
        do {
            let instance = try await model.discogs.addToCollection(username: user, folderId: folderId, releaseId: summary.id)
            var fieldErrors: [String] = []
            for (fieldId, value) in values where !value.trimmingCharacters(in: .whitespaces).isEmpty {
                do {
                    try await model.discogs.setField(username: user, folderId: folderId, releaseId: summary.id,
                                                     instanceId: instance, fieldId: fieldId, value: value)
                } catch {
                    fieldErrors.append(fields.first { $0.id == fieldId }?.name ?? "field \(fieldId)")
                }
            }
            let folderName = folders.first { $0.id == folderId }?.name ?? "Uncategorized"
            context.insert(CatalogEntry(release: summary.lite, folderName: folderName, instanceId: instance, confidence: model.usedAI ? "photo read" : "free"))
            model.settings.defaultFolderId = folderId
            library.recordAdded(summary)
            model.markAdded(summary, folder: folderName + (fieldErrors.isEmpty ? "" : " (couldn't set: \(fieldErrors.joined(separator: ", ")))"))
            dismiss()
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
