import SwiftUI
import SwiftData

@main
struct DiscogsCataloguerApp: App {
    @State private var settings = AppSettings()
    @State private var library = LibraryStore()
    @State private var history = CheckHistory()
    @State private var connectivity = Connectivity()
    @State private var playLog = PlayLogStore.shared

    init() { FlipNotifications.shared.register() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(library)
                .environment(history)
                .environment(connectivity)
                .environment(playLog)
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
    @State private var splashDone = false
    @State private var tab = Tab.check
    /// A photo handed over by another app, waiting for the Check tab to open it.
    @State private var handedOver: CapturedPhoto?
    /// Why a handed-over photo couldn't open straight away.
    @State private var handoffNote: HandoffNote?

    private enum Tab { case check, add, crate, settings }

    var body: some View {
        TabView(selection: $tab) {
            CheckView(handedOver: $handedOver)
                .tabItem { Label("Check", systemImage: "checklist") }
                .badge(history.unseenCount)
                .tag(Tab.check)
            ScanView()
                .tabItem { Label("Add", systemImage: "camera.viewfinder") }
                .tag(Tab.add)
            HistoryView()
                .tabItem { Label("My crate", systemImage: "square.stack.3d.up") }
                .tag(Tab.crate)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .badge(settings.isConfigured ? 0 : 1)
                .tag(Tab.settings)
        }
        .tint(Theme.accent)
        .fontDesign(.rounded)
        .overlay {
            // The crate dig plays while the saved collection loads, then fades into the app.
            if !(splashDone && library.loaded) {
                CrateDigSplash { withAnimation(.easeOut(duration: 0.35)) { splashDone = true } }
                    .transition(.opacity)
            }
        }
        .onOpenURL { url in
            guard PhotoHandoff.accepts(url) else { return }
            tab = .check
            // Nothing on the clipboard, or she tapped Don't Allow Paste.
            guard let photo = PhotoHandoff.take() else { handoffNote = .noPhoto; return }
            Task {
                // A check needs the saved collection; on a cold start it may still be loading.
                await library.loadSaved()
                handedOver = photo
                // Check opens it as soon as the collection is there; say so while it waits.
                if library.isEmpty { handoffNote = .waiting }
            }
        }
        .alert(item: $handoffNote) { note in
            Alert(title: Text(note.title), message: Text(note.message), dismissButton: .cancel(Text("OK")))
        }
        .task {
            async let collection: Void = library.loadSaved()
            async let checks: Void = history.loadSaved()
            _ = await (collection, checks)
        }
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
        // Never decide the collection is missing (and download it all again) before the saved copy is read.
        await library.loadSaved()
        guard connectivity.isOnline else { return }
        await library.syncIfStale(settings)
        await history.resumeWaiting(store: library, settings: settings)
    }
}

/// What to tell her when a photo from another app can't be checked yet.
private enum HandoffNote: Identifiable {
    case noPhoto, waiting
    var id: Self { self }
    var title: String {
        switch self {
        case .noPhoto: "No photo came through"
        case .waiting: "Your photo is waiting"
        }
    }
    var message: String {
        switch self {
        case .noPhoto: "Crate checks the photo on your clipboard. Copy the photo again and send it to Crate, then tap Allow Paste."
        case .waiting: "It'll open in Check once your collection has downloaded."
        }
    }
}
