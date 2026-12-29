import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store
    @State private var showSearch = false
    @State private var showSettings = false

    private struct Part: Identifiable {
        let id: String
        let stories: [Story]
        let all: [Story]
    }

    /// Each story appears once on the page, in the first part that wants it.
    private func parts(after used: [Story]) -> [Part] {
        var seen = Set(used.map(\.id))
        func take(_ name: String, _ all: [Story], _ count: Int) -> Part {
            let picked = Array(all.filter { !seen.contains($0.id) }.prefix(count))
            seen.formUnion(picked.map(\.id))
            return Part(id: name, stories: picked, all: all)
        }
        let news = store.stories
        return [
            take("Top stories", Newsroom.top(news), 4),
            take("My areas", Newsroom.inAreas(news, store.choices.areas), 4),
            take("Forest", store.forest, 4),
            take("Food", news.filter { Newsroom.food.matches($0.searchText) }, 4),
            take("Traffic", news.filter { Newsroom.traffic.matches($0.searchText) }, 4),
            take("Latest", news, 12)
        ].filter { !$0.stories.isEmpty }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if store.stories.isEmpty { empty } else {
                        let lead = Array(Newsroom.top(store.stories).prefix(4))
                        LeadPager(stories: lead)
                        ForEach(parts(after: lead)) { part in
                            PartHeader(title: part.id, all: part.all.count > part.stories.count ? part.all : [])
                            Mosaic(stories: part.stories, place: part.id)
                        }
                        if let updated = store.updated {
                            Text("You're caught up. Updated \(updated.formatted(date: .omitted, time: .shortened)).")
                                .font(.footnote).foregroundColor(Theme.soft).frame(maxWidth: .infinity).padding(28)
                        }
                    }
                }
            }
            .background(Theme.page.ignoresSafeArea())
            .refreshable { await store.refresh() }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showSearch) { SearchView().environmentObject(store) }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Notts News").font(.system(.largeTitle, design: .rounded).weight(.heavy)).foregroundColor(Theme.accent)
                    .accessibilityAddTraits(.isHeader)
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.subheadline).foregroundColor(Theme.soft)
            }
            Spacer()
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass").frame(width: 44, height: 44) }.accessibilityLabel("Search")
            Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }.accessibilityLabel("Settings")
        }
        .font(.title3.weight(.semibold)).foregroundColor(Theme.ink)
        .padding(.leading, 20).padding(.trailing, 10).padding(.top, 8).padding(.bottom, 14)
    }

    @ViewBuilder private var empty: some View {
        if store.loading {
            VStack(spacing: 8) {
                Slab(cut: 34).fill(Theme.card).frame(height: 470)
                HStack(spacing: 8) { Slab().fill(Theme.card); Slab().fill(Theme.card) }.frame(height: 200)
            }
            .padding(.horizontal, 12)
            .accessibilityElement().accessibilityLabel("Getting the news")
        } else {
            Notice(icon: "wifi.slash", title: "No news loaded", detail: "Check your connection, then try again. Settings shows which sources are working.")
            Button("Try again") { Task { await store.refresh() } }.buttonStyle(.borderedProminent).frame(maxWidth: .infinity)
        }
    }
}

struct PartHeader: View {
    let title: String
    let all: [Story]
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(.title, design: .rounded).weight(.heavy)).foregroundColor(Theme.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            if !all.isEmpty {
                NavigationLink { PartView(title: title, stories: all) } label: { Text("See all").font(.headline).frame(minHeight: 44) }
                    .accessibilityLabel("See all \(title)")
            }
        }
        .padding(.horizontal, 20).padding(.top, 26).padding(.bottom, 8)
    }
}

struct PartView: View {
    let title: String
    let stories: [Story]
    var body: some View {
        ScrollView { Mosaic(stories: stories, place: "all" + title).padding(.vertical, 12) }
            .background(Theme.page.ignoresSafeArea())
            .navigationTitle(title).navigationBarTitleDisplayMode(.large)
    }
}

struct MyNewsView: View {
    @EnvironmentObject private var store: Store
    @State private var only: String?
    @State private var showSettings = false

    private var chips: [Interest] {
        Newsroom.areas.filter { store.choices.areas.contains($0.name) } + Newsroom.topics.filter { store.choices.topics.contains($0.name) }
    }

    private var stories: [Story] {
        let picked = chips.filter { only == nil || $0.name == only }
        let mine = store.stories.filter { story in picked.contains { $0.matches(story.searchText) } }
        return Newsroom.forYou(mine, areas: store.choices.areas, topics: store.choices.topics)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if chips.isEmpty {
                    Notice(icon: "mappin.and.ellipse", title: "Make this page yours", detail: "Choose the areas and topics you care about, and their stories appear here.")
                    Button("Choose areas and topics") { showSettings = true }.buttonStyle(.borderedProminent)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("Everything", nil)
                            ForEach(chips) { chip($0.name, $0.name) }
                        }
                        .padding(.horizontal, 12)
                    }
                    .padding(.vertical, 8)
                    if stories.isEmpty {
                        Notice(icon: "checkmark.circle", title: "Nothing new here", detail: "No recent stories match. Pull down to check again.")
                    } else { Mosaic(stories: stories, place: "mine").padding(.bottom, 20) }
                }
            }
            .background(Theme.page.ignoresSafeArea())
            .refreshable { await store.refresh() }
            .navigationTitle("My news")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink { SavedView() } label: { Label("Saved", systemImage: "bookmark") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: { Label("Choose areas and topics", systemImage: "slider.horizontal.3") }
                }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
        .onChange(of: store.choices) { _ in if let name = only, !chips.contains(where: { $0.name == name }) { only = nil } }
    }

    private func chip(_ title: String, _ value: String?) -> some View {
        let on = only == value
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeOut(duration: 0.2)) { only = value }
        } label: {
            Text(title).font(.subheadline.weight(.semibold)).foregroundColor(on ? .white : Theme.ink)
                .padding(.horizontal, 18).frame(minHeight: 44)
                .background(on ? Theme.hex(0x2438C9) : Theme.card, in: Slab(cut: 11))
        }
        .buttonStyle(Press())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ForestView: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        NavigationStack {
            ScrollView {
                if store.forest.isEmpty {
                    Notice(icon: "soccerball", title: store.loading ? "Getting Forest news" : "No Forest stories yet", detail: "Pull down to check again.")
                } else { Mosaic(stories: store.forest, place: "forest").padding(.vertical, 8) }
            }
            .background(Theme.page.ignoresSafeArea())
            .refreshable { await store.refresh() }
            .navigationTitle("Forest")
        }
    }
}
