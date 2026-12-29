import SwiftUI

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
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.open(story, from: "search") }
                        } label: {
                            HStack(alignment: .top, spacing: 14) {
                                Picture(story: story).frame(width: 92, height: 74).clipShape(Slab(cut: 12))
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(story.title).font(Theme.headline(.headline)).foregroundColor(Theme.ink)
                                    Text("\(story.source), \(Age.long(story.date))").font(.caption).foregroundColor(Theme.soft)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 20).padding(.vertical, 10)
                        }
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
                        Button { store.read(link: event.link) } label: { EventTile(event: event, dates: dates(event)) }
                            .buttonStyle(Press())
                            .padding(.horizontal, 12).padding(.vertical, 4)
                    }
                    Button { store.read(link: "https://www.visit-nottinghamshire.co.uk/whats-on") } label: {
                        Label("See every event at Visit Nottinghamshire", systemImage: "arrow.up.right").frame(minHeight: 44)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    if !going.isEmpty {
                        Text("Going out, in the news").font(Theme.headline(.title2)).foregroundColor(Theme.ink)
                            .padding(.horizontal, 20).padding(.top, 14)
                        Mosaic(stories: going, place: "going").padding(.top, 10).padding(.bottom, 20)
                    }
                }
            }
            .background(Theme.page)
            .refreshable { await store.refresh() }
            .navigationTitle("What's on")
        }
    }
}

struct EventTile: View {
    let event: LocalEvent
    let dates: String
    var body: some View {
        // Reuses the story picture loader; an event without a photo gets the paving pattern.
        let picture = Story(title: event.title, summary: "", link: event.link, image: event.image, date: event.start, source: "", tags: [])
        VStack(alignment: .leading, spacing: 0) {
            Picture(story: picture).frame(height: 170)
            VStack(alignment: .leading, spacing: 5) {
                Text(dates).font(.subheadline.weight(.semibold))
                Text(event.title).font(Theme.headline(.title2))
                if !event.venue.isEmpty { Text(event.venue).font(.subheadline) }
            }
            .foregroundColor(Theme.hex(0x3B2A00)).multilineTextAlignment(.leading)
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.hex(0xFFC93C)).clipShape(Slab(cut: 24))
    }
}

struct SavedView: View {
    @EnvironmentObject private var store: Store
    var body: some View {
            Group {
                if store.saved.isEmpty {
                    ScrollView { Notice(icon: "bookmark", title: "Nothing saved", detail: "Tap the bookmark on any story to keep it here.") }
                } else {
                    List {
                        ForEach(store.saved) { story in
                            StoryRow(story: story, place: "saved")
                                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Theme.page)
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

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var mute = ""
    @State private var name = ""
    @State private var address = ""
    @State private var message: String?
    @State private var adding = false
    @State private var word = ""
    @State private var refused = false

    private func pick(_ item: String, _ path: WritableKeyPath<Choices, Set<String>>) -> Binding<Bool> {
        Binding(get: { store.choices[keyPath: path].contains(item) },
                set: { on in if on { store.choices[keyPath: path].insert(item) } else { store.choices[keyPath: path].remove(item) } })
    }

    private func addFollow() {
        let clean = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = store.choices.interests.contains { $0.name.caseInsensitiveCompare(clean) == .orderedSame }
        if clean.count > 1, !taken { store.choices.follow.append(clean) }
        word = ""
    }

    private func addMute() {
        let clean = mute.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty, !store.choices.muted.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) { store.choices.muted.append(clean) }
        mute = ""
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Alerts for what I follow", isOn: Binding(get: { store.choices.alerts }, set: { on in Task { refused = !(await store.setAlerts(on)) } }))
                    if refused { Text("Notifications are off for Notts News. Turn them on in the iPhone's Settings app.").font(.footnote).foregroundColor(.red) }
                } footer: { Text("Covers your areas, topics and followed words, plus stories several sources are running. iOS decides how often the app can check, so alerts can arrive late.") }
                Section {
                    Toggle("Open full articles straight away", isOn: Binding(get: { !store.choices.summaryFirst }, set: { store.choices.summaryFirst = !$0 }))
                } footer: { Text("Stories that come with only a summary open on the publisher's page, in Reader where it's supported. Turn this off to see the summary first.") }
                Section {
                    ForEach(store.choices.follow, id: \.self) { Text($0) }.onDelete { store.choices.follow.remove(atOffsets: $0) }
                    HStack {
                        TextField("A person, street, team or word", text: $word).onSubmit(addFollow)
                        Button("Follow", action: addFollow)
                    }
                } header: { Text("Following") } footer: { Text("Matching stories go to For you and My news. Swipe a word to remove it.") }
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
                    Text("Notts News is an independent, personal news reader. It isn't connected to any of the publishers it links to. Weather is from Open-Meteo.")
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
