import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var showCatchUp = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if store.stories.isEmpty { empty } else {
                        if Demo.page != "lower" {
                            LeadPager(stories: store.lead)
                            catchUp
                        }
                        ForEach(store.parts) { part in
                            PartHeader(title: part.id, all: part.all.count > part.stories.count ? part.all : [])
                            Mosaic(stories: part.stories, place: part.id)
                            if part.id == store.parts.first?.id, !store.pins.isEmpty {
                                PartHeader(title: "Around Nottingham", all: [])
                                MapCard()
                            }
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
        .fullScreenCover(isPresented: $showCatchUp) { CatchUpView(stories: store.briefing).environmentObject(store).tint(Theme.accent) }
        .task { if Demo.page == "catchup" { showCatchUp = true } }
    }

    private var catchUp: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showCatchUp = true
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "play.fill").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Catch up").font(Theme.headline(.title3))
                    let minutes = Briefing.minutes(store.briefing)
                    Text("\(store.briefing.count) stories, read to you in about \(minutes == 1 ? "a minute" : "\(minutes) minutes")").font(.subheadline)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .foregroundColor(Theme.hex(0x3B2A00)).padding(20).background(Theme.hex(0xFFC93C), in: Slab()).contentShape(Slab())
        }
        .buttonStyle(Press()).padding(.horizontal, 12).padding(.top, 18)
    }

    private var subtitle: String {
        let day = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "en_GB")))
        return store.newCount == 0 ? day : "\(day), \(store.newCount) new"
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Notts News").font(.system(.largeTitle, design: .rounded).weight(.heavy)).foregroundColor(Theme.accent)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.subheadline).foregroundColor(Theme.soft)
            }
            Spacer(minLength: 0)
            if let weather = store.weather {
                Label("\(weather.now)°", systemImage: weather.symbol).labelStyle(.titleAndIcon).font(.headline).fixedSize()
                    .accessibilityLabel("\(weather.words), \(weather.now) degrees. High of \(weather.high), \(weather.rain) percent chance of rain.")
                    .contextMenu { Text("\(weather.words). High \(weather.high)°, low \(weather.low)°, \(weather.rain)% chance of rain") }
            }
            Button { showSearch = true } label: { Image(systemName: "magnifyingglass").frame(width: 44, height: 44) }.accessibilityLabel("Search")
            Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }.accessibilityLabel("Settings")
        }
        .font(.title3.weight(.semibold)).foregroundColor(Theme.ink)
        .padding(.leading, 20).padding(.trailing, 10).padding(.top, 8).padding(.bottom, 14)
    }

    @ViewBuilder private var empty: some View {
        if store.loading {
            VStack(spacing: 8) {
                Skeleton().clipShape(Slab(cut: 34)).frame(height: 470)
                HStack(spacing: 8) { Skeleton().clipShape(Slab()); Skeleton().clipShape(Slab()) }.frame(height: 200)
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

    private var chips: [Interest] { store.choices.interests }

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
