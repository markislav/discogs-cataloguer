import SwiftUI
import SwiftData

@main
struct DiscogsCataloguerApp: App {
    @State private var settings = AppSettings()
    @State private var library = LibraryStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(library)
        }
        .modelContainer(for: CatalogEntry.self)
    }
}

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            CheckView()
                .tabItem { Label("Check", systemImage: "checklist") }
            ScanView()
                .tabItem { Label("Add", systemImage: "camera.viewfinder") }
            HistoryView()
                .tabItem { Label("Added", systemImage: "square.stack") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .badge(settings.isConfigured ? 0 : 1)
        }
        .tint(Theme.accent)
        .fontDesign(.rounded)
        // Keep the on-phone copy of the collection fresh (free; skipped if updated in the last 12 hours).
        .task(id: settings.username) { await library.syncIfStale(settings) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await library.syncIfStale(settings) } }
        }
    }
}
