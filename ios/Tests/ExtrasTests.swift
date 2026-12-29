import XCTest

final class ExtrasTests: XCTestCase {
    let page = URL(string: "https://example.com/news/a")!
    let now = Date(timeIntervalSince1970: 1_798_570_000)

    func story(_ title: String, _ link: String, hours: Double = 1, others: Int = 0) -> Story {
        Story(title: title, summary: "It opened today", link: link, image: nil, date: now.addingTimeInterval(-hours * 3600), source: "One", tags: [],
              others: (0..<others).map { OtherSource(source: "S\($0)", link: "\(link)/\($0)") })
    }

    func testFindsPreviewPictureInAnyAttributeOrder() {
        XCTAssertEqual(LinkPreview.image(in: "<meta content='https://example.com/p.jpg?a=1&amp;b=2' property='og:image'>", page: page), "https://example.com/p.jpg?a=1&b=2")
        XCTAssertEqual(LinkPreview.image(in: "<meta property=\"og:image\" content=\"/p.jpg\" />", page: page), "https://example.com/p.jpg")
        XCTAssertEqual(LinkPreview.image(in: "<meta name=\"twitter:image\" content=\"https://example.com/t.jpg\">", page: page), "https://example.com/t.jpg")
        XCTAssertNil(LinkPreview.image(in: "<meta property=\"og:image\" content=\"data:image/png;base64,AA\"><p>Nothing</p>", page: page))
    }

    func testReadsWeather() {
        let json = "{\"current\":{\"temperature_2m\":6.6,\"weather_code\":61},\"daily\":{\"temperature_2m_max\":[8.4],\"temperature_2m_min\":[-0.4],\"precipitation_probability_max\":[null]}}"
        let weather = Weather.read(Data(json.utf8))
        XCTAssertEqual(weather, Weather(now: 7, high: 8, low: 0, rain: 0, code: 61))
        XCTAssertEqual(weather?.words, "Rain")
        XCTAssertNil(Weather.read(Data("{}".utf8)))
    }

    func testAlertsOnlyForNewFollowedOrWidelyCoveredStories() {
        let stories = [story("Shop opens in Clifton", "https://e.com/1"), story("Shop opens in Newark", "https://e.com/2"),
                       story("Big story", "https://e.com/3", others: 2), story("Old news from Clifton", "https://e.com/4", hours: 9),
                       story("Seen in Clifton", "https://e.com/5"), story("Lead changed", "https://e.com/6", others: 2)]
        let found = Newsroom.alerts(stories, known: ["https://e.com/5", "https://e.com/6/1"], follow: Newsroom.areas.filter { $0.name == "Clifton" }, now: now)
        XCTAssertEqual(found.map(\.link), ["https://e.com/1", "https://e.com/3"])
    }

    func testBriefingWords() {
        let one = story("Shop opens", "https://e.com/1")
        XCTAssertTrue(Briefing.words(one, index: 0, count: 5, date: now).hasPrefix("Good evening. Here is your Nottingham catch-up. Shop opens. It opened today."))
        XCTAssertTrue(Briefing.words(one, index: 4, count: 5, date: now).hasPrefix("And finally. Shop opens."))
    }

    func testEveryAreaIsOnTheMap() {
        for area in Newsroom.areas { XCTAssertNotNil(MapSpots.all[area.name], area.name) }
    }

    func testArticleBlocksKeepStructureAndDropClutter() {
        let html = "<h2>First steps</h2><p>One &amp; two</p><script>bad()</script><aside>Sign up now</aside><figure><img src='https://e.com/a-300x200.jpg'><figcaption>A tram</figcaption></figure><blockquote><p>Well said</p></blockquote><ul><li>Point</li></ul><img src='https://e.com/dot.gif' width='1' height='1'>"
        XCTAssertEqual(ArticleReader.blocks(html), [Block(kind: .heading, text: "First steps"), Block(kind: .paragraph, text: "One & two"),
                                                    Block(kind: .image, text: "A tram", image: "https://e.com/a-300x200.jpg"),
                                                    Block(kind: .quote, text: "Well said"), Block(kind: .item, text: "Point")])
        XCTAssertTrue(ArticleReader.same("https://e.com/a-300x200.jpg?x=1", "https://e.com/a.jpg"))
    }

    func testReadsAuthorAndUpdatedTimeFromFeed() {
        let long = String(repeating: "A full sentence about the park. ", count: 10)
        let data = Data("<rss xmlns:dc='d' xmlns:atom='a' xmlns:content='c'><channel><item><title>T</title><link>https://e.com/1</link><dc:creator>Sam Writer</dc:creator><pubDate>Mon, 28 Dec 2026 10:00:00 +0000</pubDate><atom:updated>2026-12-28T12:00:00Z</atom:updated><content:encoded><![CDATA[<p>\(long)</p><p>\(long)</p>]]></content:encoded></item></channel></rss>".utf8)
        let story = FeedParser.stories(data, source: "One").first
        XCTAssertEqual(story?.author, "Sam Writer")
        XCTAssertEqual(story?.updated.map { $0.timeIntervalSince(story!.date) }, 7200)
        XCTAssertEqual(story?.blocks?.count, 2)
    }

    func testOnlyThePostAndEventsStartOn() {
        XCTAssertEqual(Set(Feed.builtIn.filter(\.startsOn).map(\.source)), ["Nottinghamshire Live", "Visit Nottinghamshire"])
    }

    /// Only runs when the build asks for it. Records counts, never headlines.
    func testLiveSources() async throws {
        guard ProcessInfo.processInfo.environment["LIVE"] == "1" else { throw XCTSkip("Live check not requested") }
        var lines: [String] = []
        for feed in Feed.builtIn where ["West Bridgford Wire", "My Nottingham News"].contains(feed.name) {
            guard let data = try? await Fetch.data(feed.url) else { lines.append("\(feed.name): did not load"); continue }
            let stories = FeedParser.stories(data, source: feed.name)
            var pictures = 0
            for story in stories.prefix(8) {
                var link = story.image
                if link == nil { link = await LinkPreview.find(story.link) }
                if link != nil { pictures += 1 }
            }
            let areas = Newsroom.byArea(stories).count
            lines.append("\(feed.name): \(stories.count) stories, \(stories.filter { $0.body != nil }.count) with full text, \(stories.filter { $0.blocks?.contains { $0.kind == .image } == true }.count) with photos inside, \(stories.filter { $0.author != nil }.count) with an author, \(pictures) of \(min(8, stories.count)) checked have pictures, \(areas) areas on the map")
        }
        for feed in Feed.builtIn where feed.kind == .events {
            let events = (try? await Fetch.data(feed.url)).map { FeedParser.events($0) } ?? []
            lines.append("Events: \(events.count), \(events.filter { $0.image != nil }.count) with pictures")
        }
        let weather = (try? await Fetch.data(Weather.address)).flatMap(Weather.read)
        lines.append("Weather: \(weather == nil ? "did not load" : "working")")
        try lines.joined(separator: "\n").write(toFile: "/tmp/live.txt", atomically: true, encoding: .utf8)
    }
}
