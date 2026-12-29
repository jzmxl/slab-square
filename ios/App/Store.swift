import SwiftUI

struct Page: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// A story, and the tile it was opened from so it can grow out of it.
struct Opened: Identifiable {
    let story: Story
    let place: String
    var id: String { place + story.id }
}

struct Choices: Codable, Equatable {
    var areas: Set<String> = []
    var topics: Set<String> = []
    var muted: [String] = []
    var off: Set<String> = []
    var added: [Feed] = []
    var follow: [String] = []
    var alerts = false
    /// Sources whose stories stay as summaries, by name.
    var summaryOnly: Set<String> = []
    /// Feeds a publisher has given the person, by source name.
    var access: [String: Access] = [:]

    init(areas: Set<String> = [], topics: Set<String> = []) {
        off = Set(Feed.builtIn.filter { !$0.startsOn }.map(\.url))
        self.areas = areas
        self.topics = topics
    }

    /// Settings saved by an older version load with the newer ones left at their defaults.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        areas = try box.decodeIfPresent(Set<String>.self, forKey: .areas) ?? []
        topics = try box.decodeIfPresent(Set<String>.self, forKey: .topics) ?? []
        muted = try box.decodeIfPresent([String].self, forKey: .muted) ?? []
        off = try box.decodeIfPresent(Set<String>.self, forKey: .off) ?? []
        added = try box.decodeIfPresent([Feed].self, forKey: .added) ?? []
        follow = try box.decodeIfPresent([String].self, forKey: .follow) ?? []
        alerts = try box.decodeIfPresent(Bool.self, forKey: .alerts) ?? false
        summaryOnly = try box.decodeIfPresent(Set<String>.self, forKey: .summaryOnly) ?? []
        access = try box.decodeIfPresent([String: Access].self, forKey: .access) ?? [:]
    }

    var interests: [Interest] {
        Newsroom.areas.filter { areas.contains($0.name) } + Newsroom.topics.filter { topics.contains($0.name) }
            + follow.map { Interest(name: $0, words: [$0]) }
    }
}

struct Part: Identifiable {
    let id: String
    let stories: [Story]
    let all: [Story]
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
    @Published var opened: Opened?
    @Published private(set) var lead: [Story] = []
    @Published private(set) var parts: [Part] = []
    @Published private(set) var byArea: [(area: String, stories: [Story])] = []
    @Published private(set) var weather: Weather?
    private(set) var lastVisit = Date()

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
        if !UserDefaults.standard.bool(forKey: "postOnly") {
            // Once only: updating from an older version switches to the Post alone. Added feeds are left on.
            choices.off.formUnion(Feed.builtIn.filter { !$0.startsOn }.map(\.url))
            keep(choices, "choices")
            UserDefaults.standard.set(true, forKey: "postOnly")
        }
        saved = kept("saved") ?? []
        read = kept("read") ?? []
        weather = kept("weather")
        lastVisit = kept("visit") ?? Date()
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
        async let sky = try? Fetch.data(Weather.address)
        let wanted = feeds.filter { !choices.off.contains($0.url) }
        var worked = false
        await withTaskGroup(of: (Feed, Data?).self) { group in
            for feed in wanted {
                let access = feed.kind == .news ? choices.access[feed.source] : nil
                let key = access == nil ? "" : Keys.read(feed.source)
                group.addTask {
                    // If the publisher's own feed fails, the public one still brings the headlines.
                    if let access, let data = try? await Fetch.licensed(access, key: key), !FeedParser.stories(data, source: "").isEmpty { return (feed, data) }
                    return (feed, try? await Fetch.data(feed.url))
                }
            }
            for await (feed, data) in group {
                guard let data else { status[feed.url] = .failed; continue }
                if feed.kind == .events {
                    let found = FeedParser.events(data)
                    status[feed.url] = found.isEmpty ? .failed : .working(found.count)
                    if !found.isEmpty { cache.events = found; worked = true }
                } else {
                    let found = FeedParser.stories(data, source: feed.source)
                    status[feed.url] = found.isEmpty ? .failed : .working(found.count)
                    if !found.isEmpty { cache.raw[feed.url] = found; worked = true }
                }
            }
        }
        if let found = await sky.flatMap(Weather.read) { weather = found; keep(found, "weather") }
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
        layOut()
    }

    /// Works out the home page once per refresh, so scrolling never has to.
    private func layOut() {
        lead = Array(Newsroom.top(stories).prefix(4))
        byArea = Newsroom.byArea(stories)
        var seen = Set(lead.map(\.id))
        // Each story appears once, in the first part that wants it.
        func take(_ name: String, _ all: [Story], _ count: Int) -> Part {
            let picked = Array(all.filter { !seen.contains($0.id) }.prefix(count))
            seen.formUnion(picked.map(\.id))
            return Part(id: name, stories: picked, all: all)
        }
        let interests = choices.interests
        parts = [
            take("Top stories", Newsroom.top(stories), 4),
            take("For you", stories.filter { story in interests.contains { $0.matches(story.searchText) } }, 4),
            take("Forest", forest, 4),
            take("Food", stories.filter { Newsroom.food.matches($0.searchText) }, 4),
            take("Traffic", stories.filter { Newsroom.traffic.matches($0.searchText) }, 4),
            take("Latest", stories, 12)
        ].filter { !$0.stories.isEmpty }
    }

    var briefing: [Story] { Array((lead + (parts.first?.stories ?? [])).prefix(6)) }

    func isNew(_ story: Story) -> Bool { story.date > lastVisit && !read.contains(story.id) }
    var newCount: Int { stories.filter(isNew).count }

    /// Called as the app closes, so the next visit knows what is new.
    func leave() {
        guard !Demo.isOn else { return }
        lastVisit = Date()
        keep(lastVisit, "visit")
        if choices.alerts { Alerts.schedule() }
    }

    func setAlerts(_ on: Bool) async -> Bool {
        if on {
            guard await Alerts.allow() else { return false }
            Alerts.schedule()
        } else { Alerts.cancel() }
        choices.alerts = on
        return true
    }

    func backgroundCheck() async {
        guard choices.alerts else { return }
        Alerts.schedule()
        let known = Set((stories + forest).flatMap { [$0.link] + $0.others.map(\.link) })
        guard !known.isEmpty else { return await refresh() }
        await refresh()
        var sent = Set<String>()
        let all = (stories + forest).filter { sent.insert($0.id).inserted }
        await Alerts.send(Newsroom.alerts(all, known: known, follow: choices.interests))
    }

    func open(_ story: Story, from place: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        opened = Opened(story: story, place: place)
        markRead(story.id)
    }

    func markRead(_ id: String) {
        read.insert(id)
        if read.count > 1500 { read = read.intersection(Set((stories + forest + saved).map(\.id))) }
        keep(read, "read")
    }

    func read(link: String) {
        if let url = SafeLink.web(link) { reading = Page(url: url) }
    }

    /// A tap on the widget or an alert: the app's own page if it has the story, otherwise the publisher's.
    func arrive(_ link: URL) {
        let address = link.absoluteString
        opened = nil
        reading = nil
        if let story = (stories + forest + saved).first(where: { $0.link == address || $0.others.contains { $0.link == address } }) {
            opened = Opened(story: story, place: "link")
        } else {
            reading = Page(url: link)
        }
    }

    var sourceNames: [String] {
        var seen = Set<String>()
        return feeds.filter { $0.kind != .events }.map(\.source).filter { seen.insert($0).inserted }
    }

    func fullCount(_ source: String) -> Int {
        var seen = Set<String>()
        return feeds.filter { $0.source == source }.flatMap { cache.raw[$0.url] ?? [] }.filter { $0.body != nil && seen.insert($0.id).inserted }.count
    }

    func setAccess(_ access: Access, key: String, for source: String) async -> (ok: Bool, text: String) {
        guard !access.address.isEmpty else { return (false, "Enter the feed address the publisher gave you.") }
        do {
            let found = FeedParser.stories(try await Fetch.licensed(access, key: key), source: source)
            guard !found.isEmpty else { return (false, "It loaded, but it isn't an RSS feed this app can read. Ask the publisher which format it is.") }
            Keys.save(key, for: source)
            choices.access[source] = access
            await refresh()
            let full = found.filter { $0.body != nil }.count
            return (true, "Saved. \(found.count) stories, \(full) with the full article.")
        } catch Fetch.Problem.address { return (false, "The address needs to start with https.")
        } catch Fetch.Problem.refused { return (false, "The publisher's server refused the key. Check the key and header name.")
        } catch Fetch.Problem.server(let code) { return (false, "The publisher's server answered with error \(code).")
        } catch { return (false, "It didn't load. Check the address and your connection.") }
    }

    func removeAccess(_ source: String) {
        Keys.save("", for: source)
        choices.access[source] = nil
        Task { await refresh() }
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
        weather = Weather(now: 7, high: 9, low: 3, rain: 20, code: 2)
        lastVisit = Date().addingTimeInterval(-3000)
        layOut()
    }
}

/// Invented stories and drawn pictures, used only for test pictures of the app.
enum Demo {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-demo")
    static let page = isOn ? UserDefaults.standard.string(forKey: "page") ?? "" : ""
    static let opensStory = isOn && UserDefaults.standard.bool(forKey: "open")
    private static let began = Date()
    static func begin() { _ = began }
    /// Test runs only: records when the first screen appeared and when the main thread was next free.
    static func noteLaunch() {
        guard isOn else { return }
        let shown = Date().timeIntervalSince(began)
        DispatchQueue.main.async {
            let free = Date().timeIntervalSince(began)
            try? String(format: "first screen %.2fs, ready %.2fs", shown, free).write(toFile: "/tmp/launch.txt", atomically: true, encoding: .utf8)
        }
    }
    static let startTab = max(0, min(4, UserDefaults.standard.integer(forKey: "tab")))

    private static func make(_ number: Int, _ title: String, _ summary: String, _ minutes: Double, others: Int = 0, photo: Bool = true, full: Bool = false) -> Story {
        Story(title: title, summary: summary, link: "https://example.com/\(number)", image: photo ? "https://example.com/picture/\(number)" : nil,
              date: Date().addingTimeInterval(-minutes * 60), source: "Sample source", tags: [],
              others: (0..<others).map { OtherSource(source: "Sample source \($0 + 2)", link: "https://example.com/\(number)/other\($0)") },
              body: full ? [summary, "Crews will lift the old rails overnight and lay new ones by the Sunday evening of each weekend.",
                            "Tickets will be accepted on local buses while the work is going on, and extra staff will be at the busiest stops."] : nil)
    }
    static let stories = [
        make(1, "Tram line to close for two weekends while track is replaced", "Replacement buses will run between Beeston and the city.", 25, others: 2, full: true),
        make(2, "Market traders win longer opening hours", "Stalls can stay open until nine from the spring.", 41),
        make(3, "New walk-in clinic opens in Clifton", "It is open seven days a week and needs no appointment.", 64, others: 1),
        make(4, "Family bakery takes over empty bank", "The counter opens on Saturday morning.", 130),
        make(5, "Library reopens after a year of repairs", "The roof and the children's room are both new.", 210),
        make(6, "Riverside path clear again after flooding", "Walkers have the full route back.", 230, photo: false),
        make(7, "School choir reaches the national final", "Forty pupils will travel in March.", 260),
        make(8, "Council backs plan for a new city park", "Work could start next autumn.", 300),
        make(9, "Street food hall plans a second site in Beeston", "Twelve kitchens would share one roof.", 340),
        make(10, "Tram stop gets a mural by local artists", "The Beeston design took six weeks.", 400),
        make(11, "Cafe swaps cash for a pay-what-you-can menu", "The first week was fully booked.", 460, photo: false),
        make(12, "Volunteers plant a thousand trees in Clifton", "The new wood runs down to the river.", 520)
    ]
    static let forest = [
        make(21, "Nottingham Forest snatch it with a late winner", "A stoppage-time header settled it.", 55, others: 1),
        make(22, "Young keeper signs first Nottingham Forest deal", "He joined the academy at nine.", 300),
        make(23, "City Ground tickets go on sale on Friday", "Members get the first two days.", 420, photo: false),
        make(24, "Nottingham Forest women climb to second", "Three goals came before the break.", 600)
    ]
    static let events = [
        LocalEvent(title: "Free music in the square", summary: "Local bands from midday.", link: "https://example.com/e1", image: "https://example.com/picture/31", venue: "City centre", start: Date(), end: Date()),
        LocalEvent(title: "Makers' market", summary: "Forty stalls of handmade gifts.", link: "https://example.com/e2", image: "https://example.com/picture/33", venue: "Beeston", start: Date().addingTimeInterval(172_800), end: Date().addingTimeInterval(864_000))
    ]

    /// A simple drawn landscape, different for each story.
    static func picture(_ link: String) -> UIImage? {
        let seed = Int(link.split(separator: "/").last ?? "") ?? 1
        var random = SeededRandom(seed)
        let skies: [UIColor] = [UIColor(red: 0.96, green: 0.70, blue: 0.45, alpha: 1), UIColor(red: 0.62, green: 0.82, blue: 0.90, alpha: 1), UIColor(red: 0.80, green: 0.76, blue: 0.93, alpha: 1)]
        let grounds: [UIColor] = [UIColor(red: 0.23, green: 0.14, blue: 0.34, alpha: 1), UIColor(red: 0.13, green: 0.38, blue: 0.40, alpha: 1), UIColor(red: 0.20, green: 0.22, blue: 0.45, alpha: 1)]
        let size = CGSize(width: 900, height: 900)
        return UIGraphicsImageRenderer(size: size).image { context in
            skies[seed % 3].setFill(); context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 1, alpha: 0.7).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: CGFloat.random(in: 120...680, using: &random), y: 130, width: 120, height: 120))
            for layer in 0..<2 {
                grounds[seed % 3].withAlphaComponent(layer == 0 ? 0.55 : 1).setFill()
                var x: CGFloat = 0
                while x < size.width {
                    let width = CGFloat.random(in: 70...170, using: &random), height = CGFloat.random(in: 260...480, using: &random) - CGFloat(layer) * 130
                    context.fill(CGRect(x: x, y: 760 - height, width: width, height: height + 200))
                    x += width
                }
            }
            UIColor(white: 0.1, alpha: 0.35).setFill(); context.fill(CGRect(x: 0, y: 740, width: 900, height: 160))
        }
    }
}
