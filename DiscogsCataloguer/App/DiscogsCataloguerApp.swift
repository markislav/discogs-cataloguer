import SwiftUI
import SwiftData

@main
struct DiscogsCataloguerApp: App {
    @State private var settings = AppSettings()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
        }
        .modelContainer(for: CatalogEntry.self)
    }
}

struct RootView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        TabView {
            ScanView()
                .tabItem { Label("Scan", systemImage: "camera.viewfinder") }
            HistoryView()
                .tabItem { Label("Catalogued", systemImage: "square.stack") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .badge(settings.isConfigured ? 0 : 1)
        }
    }
}
