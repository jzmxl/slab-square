import SwiftUI

struct Page: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct Choices: Codable, Equatable {
    var areas: Set<String> = []
    var topics: Set<String> = []
    var muted: [String] = []
    var off: Set<String> = []
    var added: [Feed] = []
}

enum FeedStatus: Equatable {
    case working(Int)
    case failed
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var stories: [Story] = []
    @Published private(set) var forest: [Story] = []
    @Published private(set) var events: [LocalEvent] = []
    @Published private(set) var status: [String: FeedStatus] = [:]
    @Published private(set) var updated: Date?
    @Published private(set) var loading = false
    @Published private(set) var saved: [Story] = []
    @Published private(set) var read: Set<String> = []
    @Published var choices = Choices() { didSet { if choices != oldValue { keep(choices, "choices"); arrange() } } }
    @Published var reading: Page?

    private struct Cache: Codable {
        var raw: [String: [Story]] = [:]
        var events: [LocalEvent] = []
        var updated: Date?
    }
    private var cache = Cache()
    private var cacheFile: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("news.json")
    }

    var feeds: [Feed] { Feed.builtIn + choices.added }

    init() {
        if Demo.isOn { loadDemo(); return }
        choices = kept("choices") ?? Choices()
        saved = kept("saved") ?? []
        read = kept("read") ?? []
        if let data = try? Data(contentsOf: cacheFile), let old = try? JSONDecoder().decode(Cache.self, from: data) { cache = old }
        arrange()
    }

    func refreshIfOld() async {
        if let updated, Date().timeIntervalSince(updated) < 300 { return }
        await refresh()
    }

    func refresh() async {
        guard !loading, !Demo.isOn else { return }
        loading = true
        defer { loading = false }
        let wanted = feeds.filter { !choices.off.contains($0.url) }
        var worked = false
        await withTaskGroup(of: (Feed, Data?).self) { group in
            for feed in wanted {
                group.addTask { (feed, try? await Fetch.data(feed.url)) }
            }
            for await (feed, data) in group {
                guard let data else { status[feed.url] = .failed; continue }
                if feed.kind == .events {
                    let found = FeedParser.events(data)
                    status[feed.url] = found.isEmpty ? .failed : .working(found.count)
                    if !found.isEmpty { cache.events = found; worked = true }
                } else {
                    let source = feed.name.components(separatedBy: ", Forest")[0]
                    let found = FeedParser.stories(data, source: source)
                    status[feed.url] = found.isEmpty ? .failed : .working(found.count)
                    if !found.isEmpty { cache.raw[feed.url] = found; worked = true }
                }
            }
        }
        if worked {
            cache.updated = Date()
            if let data = try? JSONEncoder().encode(cache) { try? data.write(to: cacheFile, options: .atomic) }
        }
        arrange()
    }

    private func arrange() {
        guard !Demo.isOn else { return }
        let oldest = Date().addingTimeInterval(-10 * 24 * 3600)
        func from(_ kinds: [Feed.Kind]) -> [Story] {
            feeds.filter { kinds.contains($0.kind) && !choices.off.contains($0.url) }
                .flatMap { cache.raw[$0.url] ?? [] }
                .filter { $0.date > oldest }
        }
        let news = Newsroom.withoutMuted(from([.news]), muted: choices.muted)
        stories = Newsroom.group(news)
        let forestNews = Newsroom.withoutMuted(from([.forest]), muted: choices.muted)
        forest = Newsroom.group(forestNews + news.filter { Newsroom.forest.matches($0.searchText) })
        let today = Dates.london.startOfDay(for: Date())
        events = choices.off.contains(where: { off in feeds.contains { $0.url == off && $0.kind == .events } }) ? [] : cache.events.filter { $0.end >= today }
        updated = cache.updated
    }

    func open(_ story: Story) { open(link: story.link, markRead: story.id) }

    func open(link: String, markRead id: String? = nil) {
        guard let url = SafeLink.web(link) else { return }
        if let id {
            read.insert(id)
            if read.count > 1500 { read = read.intersection(Set((stories + forest + saved).map(\.id))) }
            keep(read, "read")
        }
        reading = Page(url: url)
    }

    func isSaved(_ story: Story) -> Bool { saved.contains { $0.id == story.id } }

    func toggleSaved(_ story: Story) {
        if isSaved(story) { saved.removeAll { $0.id == story.id } } else { saved.insert(story, at: 0) }
        keep(saved, "saved")
    }

    /// Returns a message for the person if the address can't be used.
    func addFeed(name: String, address: String) async -> String? {
        var clean = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.contains("://") { clean = "https://" + clean }
        guard let url = SafeLink.web(clean), url.scheme == "https" else { return "Enter a web address that starts with https." }
        guard !feeds.contains(where: { $0.url == clean }) else { return "You already have that source." }
        guard let data = try? await Fetch.data(clean) else { return "That address didn't load. Check it and try again." }
        guard !FeedParser.stories(data, source: "").isEmpty else { return "That page isn't a news feed. Look for its RSS address." }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        choices.added.append(Feed(name: title.isEmpty ? (url.host ?? clean) : title, url: clean, kind: .news))
        await refresh()
        return nil
    }

    private func keep<T: Encodable>(_ value: T, _ key: String) {
        guard !Demo.isOn, let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private func kept<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func loadDemo() {
        choices = Choices(areas: ["Beeston", "Clifton"], topics: ["Food"])
        stories = Demo.stories
        forest = Demo.forest
        events = Demo.events
        saved = Array(Demo.stories.prefix(2))
        updated = Date()
    }
}

/// Invented stories, used only for test pictures of the app.
enum Demo {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-demo")
    static let startTab = max(0, min(4, UserDefaults.standard.integer(forKey: "tab")))

    private static func make(_ title: String, _ summary: String, _ minutes: Double, _ others: Int = 0) -> Story {
        Story(title: title, summary: summary, link: "https://example.com/\(abs(title.hashValue))", image: nil,
              date: Date().addingTimeInterval(-minutes * 60), source: "Sample source", tags: [],
              others: (0..<others).map { OtherSource(source: "Sample source \($0 + 2)", link: "https://example.com/other\($0)") })
    }
    static let stories = [
        make("Tram line to close for two weekends while track is replaced", "Replacement buses will run between Beeston and the city.", 25, 2),
        make("Market traders win longer opening hours", "Stalls can stay open until nine from the spring.", 41),
        make("New walk-in clinic opens in Clifton", "It is open seven days a week and needs no appointment.", 64, 1),
        make("Family bakery takes over empty bank", "The food counter opens on Saturday morning.", 130),
        make("Library reopens after a year of repairs", "The roof and the children's room are both new.", 210)
    ]
    static let forest = [
        make("Late winner sends the away end wild", "A stoppage-time header settled it.", 55, 1),
        make("Young keeper signs first professional deal", "He joined the academy at nine.", 300)
    ]
    static let events = [
        LocalEvent(title: "Free music in the square", summary: "Local bands from midday.", link: "https://example.com/e1", image: nil, venue: "City centre", start: Date(), end: Date()),
        LocalEvent(title: "Makers' market", summary: "Forty stalls of handmade gifts.", link: "https://example.com/e2", image: nil, venue: "Beeston", start: Date().addingTimeInterval(172_800), end: Date().addingTimeInterval(864_000))
    ]
}
