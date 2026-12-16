import SwiftUI
import SwiftData

@main
struct DiscogsCataloguerApp: App {
    @State private var settings = AppSettings()
    @State private var library = LibraryStore()
    @State private var history = CheckHistory()
    @State private var connectivity = Connectivity()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(library)
                .environment(history)
                .environment(connectivity)
        }
        .modelContainer(for: CatalogEntry.self)
    }
}

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(CheckHistory.self) private var history
    @Environment(Connectivity.self) private var connectivity
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            CheckView()
                .tabItem { Label("Check", systemImage: "checklist") }
                .badge(history.unseenCount)
            ScanView()
                .tabItem { Label("Add", systemImage: "camera.viewfinder") }
            HistoryView()
                .tabItem { Label("My crate", systemImage: "square.stack.3d.up") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .badge(settings.isConfigured ? 0 : 1)
        }
        .tint(Theme.accent)
        .fontDesign(.rounded)
        // Keep the on-phone copy of the collection fresh (free; skipped if updated in the last 12 hours).
        .task(id: settings.username) { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
        // Back in signal: finish shelf checks that were made without it.
        .onChange(of: connectivity.isOnline) { _, online in
            if online { Task { await refresh() } }
        }
    }

    private func refresh() async {
        guard connectivity.isOnline else { return }
        await library.syncIfStale(settings)
        await history.resumeWaiting(store: library, settings: settings)
    }
}
