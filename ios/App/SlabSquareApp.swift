import SwiftUI

@main
struct SlabSquareApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Theme.green)
                .task { await store.refreshIfOld() }
                .onChange(of: phase) { new in
                    if new == .active { Task { await store.refreshIfOld() } }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @State private var tab = Demo.startTab

    var body: some View {
        TabView(selection: $tab) {
            NewsView().tabItem { Label("News", systemImage: "newspaper") }.tag(0)
            ForestView().tabItem { Label("Forest", systemImage: "soccerball") }.tag(1)
            WhatsOnView().tabItem { Label("What's on", systemImage: "calendar") }.tag(2)
            PuzzlesView().tabItem { Label("Puzzles", systemImage: "puzzlepiece") }.tag(3)
            SavedView().tabItem { Label("Saved", systemImage: "bookmark") }.tag(4)
        }
        .sheet(item: $store.reading) { page in
            Reader(url: page.url).ignoresSafeArea()
        }
        .onOpenURL { url in
            if let link = SafeLink.fromApp(url) { store.reading = Page(url: link) }
        }
    }
}
