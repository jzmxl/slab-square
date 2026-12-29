import SwiftUI

struct NewsView: View {
    enum Section: String, CaseIterable { case forYou = "For you", latest = "Latest", areas = "My areas", traffic = "Traffic", food = "Food" }

    @EnvironmentObject private var store: Store
    @State private var section = Section.forYou
    @State private var showSearch = false
    @State private var showSettings = false

    private var shown: [Story] {
        switch section {
        case .forYou: return Array(Newsroom.forYou(store.stories, areas: store.choices.areas, topics: store.choices.topics).prefix(40))
        case .latest: return store.stories
        case .areas: return Newsroom.inAreas(store.stories, store.choices.areas)
        case .traffic: return store.stories.filter { Newsroom.traffic.matches($0.searchText) }
        case .food: return store.stories.filter { Newsroom.food.matches($0.searchText) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Slab Square").font(Theme.headline(.title)).foregroundColor(Theme.green)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showSearch = true } label: { Image(systemName: "magnifyingglass").frame(width: 44, height: 44) }
                    .accessibilityLabel("Search")
                Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44) }
                    .accessibilityLabel("Settings")
            }
            .font(.title3)
            .padding(.leading, 20).padding(.trailing, 8).padding(.top, 4)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(Section.allCases, id: \.self) { item in
                        Button { section = item } label: {
                            Text(item.rawValue)
                                .fontWeight(section == item ? .semibold : .regular)
                                .foregroundColor(section == item ? Theme.green : Theme.soft)
                                .frame(minHeight: 44)
                                .overlay(alignment: .bottom) { if section == item { Theme.green.frame(height: 3) } }
                        }
                        .accessibilityAddTraits(section == item ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            Divider()

            ScrollView {
                let list = shown
                if list.isEmpty { empty } else {
                    StoryList(stories: list)
                    if let updated = store.updated {
                        Text("You're caught up. Updated \(updated.formatted(date: .omitted, time: .shortened)).")
                            .font(.footnote).foregroundColor(Theme.green)
                            .frame(maxWidth: .infinity).padding(16).background(Theme.mint)
                    }
                }
            }
            .id(section)
            .refreshable { await store.refresh() }
        }
        .background(Theme.page.ignoresSafeArea())
        .sheet(isPresented: $showSearch) { SearchView().environmentObject(store) }
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(store) }
    }

    @ViewBuilder private var empty: some View {
        if store.loading {
            ProgressView("Getting the news").padding(60)
        } else if store.stories.isEmpty {
            VStack(spacing: 0) {
                Notice(icon: "wifi.slash", title: "No news loaded", detail: "Check your connection, then try again. Settings shows which sources are working.")
                Button("Try again") { Task { await store.refresh() } }.buttonStyle(.borderedProminent)
            }
        } else if section == .areas && store.choices.areas.isEmpty {
            VStack(spacing: 0) {
                Notice(icon: "mappin.and.ellipse", title: "Choose your areas", detail: "Pick the parts of Nottingham you want to follow.")
                Button("Choose areas") { showSettings = true }.buttonStyle(.borderedProminent)
            }
        } else {
            Notice(icon: "checkmark.circle", title: "Nothing here right now", detail: "No recent stories match this section. Pull down to check again.")
        }
    }
}

struct SearchView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var results: [Story] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 1 else { return [] }
        var seen = Set<String>()
        return (store.stories + store.forest).filter { $0.searchText.localizedCaseInsensitiveContains(clean) && seen.insert($0.id).inserted }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                let found = results
                if found.isEmpty {
                    Notice(icon: "magnifyingglass", title: query.count > 1 ? "No matches" : "Search recent stories",
                           detail: query.count > 1 ? "Try a shorter word or a place name." : "Covers the last ten days from all your sources.")
                }
                LazyVStack(spacing: 0) {
                    ForEach(found) { story in
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.open(story) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(story.title).font(Theme.headline(.headline)).foregroundColor(Theme.ink)
                                Byline(story: story).foregroundColor(Theme.soft)
                            }
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 20).padding(.vertical, 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Divider().padding(.leading, 20)
                    }
                }
            }
            .background(Theme.page)
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Word, place or name")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct ForestView: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        NavigationStack {
            ScrollView {
                if store.forest.isEmpty {
                    Notice(icon: "soccerball", title: store.loading ? "Getting Forest news" : "No Forest stories yet", detail: "Pull down to check again.")
                } else { StoryList(stories: store.forest) }
            }
            .background(Theme.page)
            .refreshable { await store.refresh() }
            .navigationTitle("Forest")
        }
    }
}

struct WhatsOnView: View {
    @EnvironmentObject private var store: Store

    private func dates(_ event: LocalEvent) -> String {
        let today = Dates.london.startOfDay(for: Date())
        if event.end == event.start || Dates.london.isDate(event.start, inSameDayAs: event.end) { return Dates.day(event.start) }
        return event.start < today ? "Until \(Dates.day(event.end))" : "\(Dates.day(event.start)) to \(Dates.day(event.end))"
    }

    var body: some View {
        let going = store.stories.filter { Newsroom.goingOut.matches($0.searchText) }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(store.events) { event in
                        Button { store.open(link: event.link) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                if let image = event.image { Photo(link: image).frame(height: 150) }
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(dates(event)).font(.subheadline.weight(.semibold)).foregroundColor(Theme.green)
                                    Text(event.title).font(Theme.headline(.title3)).foregroundColor(Theme.ink)
                                    if !event.venue.isEmpty { Text(event.venue).font(.subheadline).foregroundColor(Theme.soft) }
                                }
                                .multilineTextAlignment(.leading)
                                .padding(16)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.mint)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20).padding(.vertical, 7)
                    }
                    Button { store.open(link: "https://www.visit-nottinghamshire.co.uk/whats-on") } label: {
                        Label("See every event at Visit Nottinghamshire", systemImage: "arrow.up.right").frame(minHeight: 44)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    if !going.isEmpty {
                        Text("Going out, in the news").font(Theme.headline(.title2)).foregroundColor(Theme.ink)
                            .padding(.horizontal, 20).padding(.top, 14)
                        ForEach(going) { story in
                            StoryRow(story: story)
                            Divider().padding(.leading, 20)
                        }
                    }
                }
            }
            .background(Theme.page)
            .refreshable { await store.refresh() }
            .navigationTitle("What's on")
        }
    }
}

struct SavedView: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        NavigationStack {
            Group {
                if store.saved.isEmpty {
                    ScrollView { Notice(icon: "bookmark", title: "Nothing saved", detail: "Touch and hold any story, then choose Save.") }
                } else {
                    List {
                        ForEach(store.saved) { story in
                            StoryRow(story: story)
                                .listRowInsets(EdgeInsets()).listRowBackground(Theme.page)
                                .swipeActions { Button("Remove", role: .destructive) { store.toggleSaved(story) } }
                        }
                    }
                    .listStyle(.plain).scrollContentBackground(.hidden)
                }
            }
            .background(Theme.page)
            .navigationTitle("Saved")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var mute = ""
    @State private var name = ""
    @State private var address = ""
    @State private var message: String?
    @State private var adding = false

    private func pick(_ item: String, _ path: WritableKeyPath<Choices, Set<String>>) -> Binding<Bool> {
        Binding(get: { store.choices[keyPath: path].contains(item) },
                set: { on in if on { store.choices[keyPath: path].insert(item) } else { store.choices[keyPath: path].remove(item) } })
    }

    private func addMute() {
        let clean = mute.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty, !store.choices.muted.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) { store.choices.muted.append(clean) }
        mute = ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("My areas") { ForEach(Newsroom.areas) { Toggle($0.name, isOn: pick($0.name, \.areas)) } }
                Section("More of these") { ForEach(Newsroom.topics) { Toggle($0.name, isOn: pick($0.name, \.topics)) } }
                Section {
                    ForEach(store.choices.muted, id: \.self) { Text($0) }
                        .onDelete { store.choices.muted.remove(atOffsets: $0) }
                    HStack {
                        TextField("Word or name", text: $mute).onSubmit(addMute)
                        Button("Mute", action: addMute)
                    }
                } header: { Text("Muted") } footer: { Text("Stories with these words are hidden. Swipe a word to remove it.") }
                Section {
                    ForEach(store.feeds) { feed in
                        Toggle(isOn: Binding(get: { !store.choices.off.contains(feed.url) },
                                             set: { on in
                                                 if on { store.choices.off.remove(feed.url); Task { await store.refresh() } } else { store.choices.off.insert(feed.url) }
                                             })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(feed.name)
                                Text(line(feed)).font(.caption).foregroundColor(store.status[feed.url] == .failed ? .red : Theme.soft)
                            }
                        }
                    }
                } header: { Text("Sources") }
                Section {
                    TextField("Name", text: $name)
                    TextField("RSS address", text: $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(adding ? "Checking" : "Add source") {
                        guard !adding else { return }
                        adding = true
                        Task {
                            message = await store.addFeed(name: name, address: address)
                            if message == nil { name = ""; address = "" }
                            adding = false
                        }
                    }
                    if let message { Text(message).font(.footnote).foregroundColor(.red) }
                    ForEach(store.choices.added) { Text($0.name) }.onDelete { store.choices.added.remove(atOffsets: $0) }
                } header: { Text("Add a source") }
                Section {
                    Text("Slab Square is an independent, personal news reader. It isn't connected to any of the publishers it links to. Articles open on their own websites.")
                        .font(.footnote).foregroundColor(Theme.soft)
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func line(_ feed: Feed) -> String {
        if store.choices.off.contains(feed.url) { return "Off" }
        switch store.status[feed.url] {
        case .working(let count): return "Working, \(count) \(feed.kind == .events ? "events" : "stories")"
        case .failed: return "Not working right now"
        case nil: return "Not checked yet"
        }
    }
}
