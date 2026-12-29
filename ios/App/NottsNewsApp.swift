import SwiftUI

@main
struct NottsNewsApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Theme.accent)
                .task { await store.refreshIfOld() }
                .onChange(of: phase) { new in
                    if new == .active { Task { await store.refreshIfOld() } }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @Namespace private var space
    @State private var tab = Demo.startTab

    var body: some View {
        TabView(selection: $tab) {
            HomeView().tabItem { Label("News", systemImage: "square.grid.2x2") }.tag(0)
            MyNewsView().tabItem { Label("My news", systemImage: "mappin.and.ellipse") }.tag(1)
            ForestView().tabItem { Label("Forest", systemImage: "soccerball") }.tag(2)
            WhatsOnView().tabItem { Label("What's on", systemImage: "ticket") }.tag(3)
            PuzzlesView().tabItem { Label("Puzzles", systemImage: "puzzlepiece") }.tag(4)
        }
        .environment(\.growSpace, space)
        .fullScreenCover(item: $store.opened) { item in
            ArticleView(story: item.story)
                .environmentObject(store)
                .tint(Theme.accent)
                .grows(from: item.id, in: space)
        }
        .sheet(item: $store.reading) { page in Reader(url: page.url).ignoresSafeArea() }
        .onOpenURL { url in
            guard let link = SafeLink.fromApp(url) else { return }
            store.arrive(link)
        }
        .task {
            if Demo.opensStory, let first = store.stories.first {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                store.open(first, from: "lead")
            }
        }
    }
}
