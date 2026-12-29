import SwiftUI
import UserNotifications

@main
struct NottsNewsApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    init() {
        Demo.begin()
        URLCache.shared = URLCache(memoryCapacity: 40_000_000, diskCapacity: 250_000_000)
        UNUserNotificationCenter.current().delegate = Alerts.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Theme.accent)
                .task {
                    Alerts.shared.open = { store.arrive($0) }
                    await store.refreshIfOld()
                }
                .onChange(of: phase) { new in
                    if new == .active { Task { await store.refreshIfOld() } }
                    if new == .background { store.leave() }
                }
        }
        .backgroundTask(.appRefresh(Alerts.task)) { await store.backgroundCheck() }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @Namespace private var space
    @State private var tab = Demo.startTab
    @State private var showMap = false
    @State private var showWelcome = false
    @AppStorage("welcomed") private var welcomed = false

    var body: some View {
        TabView(selection: $tab) {
            HomeView().tabItem { Label("News", systemImage: "square.grid.2x2") }.tag(0)
            MyNewsView().tabItem { Label("My news", systemImage: "mappin.and.ellipse") }.tag(1)
            ForestView().tabItem { Label("Forest", systemImage: "soccerball") }.tag(2)
            WhatsOnView().tabItem { Label("What's on", systemImage: "ticket") }.tag(3)
            PuzzlesView().tabItem { Label("Puzzles", systemImage: "puzzlepiece") }.tag(4)
        }
        .environment(\.growSpace, space)
        .onAppear { Demo.noteLaunch() }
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
        .fullScreenCover(isPresented: $showWelcome) {
            WelcomeView { welcomed = true; showWelcome = false }.environmentObject(store)
        }
        .fullScreenCover(isPresented: $showMap) { NavigationStack { MapPage() }.environmentObject(store) }
        .task {
            showMap = Demo.page == "map"
            showWelcome = Demo.page == "welcome" || (!Demo.isOn && !welcomed && store.choices.areas.isEmpty)
            if Demo.opensStory, let first = store.stories.first {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                store.open(first, from: "lead")
            }
        }
    }
}
