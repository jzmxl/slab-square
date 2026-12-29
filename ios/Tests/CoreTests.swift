import XCTest

final class CoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_798_570_000)

    func story(_ title: String, _ source: String, hours: Double, link: String? = nil, summary: String = "") -> Story {
        Story(title: title, summary: summary, link: link ?? "https://example.com/\(source)/\(title.count)-\(hours)", image: nil,
              date: now.addingTimeInterval(-hours * 3600), source: source, tags: [])
    }

    func feed(_ items: String) -> Data {
        Data("<?xml version=\"1.0\"?><rss version=\"2.0\" xmlns:media=\"m\" xmlns:content=\"c\" xmlns:xCal=\"x\"><channel><title>Feed</title><link>https://example.com</link>\(items)</channel></rss>".utf8)
    }

    func testReadsStoryWithCDATAEntitiesAndLargestPicture() {
        let data = feed("""
        <item><title><![CDATA[Baker&#8217;s caf&eacute; &amp; shop opens]]></title><link>https://example.com/a</link>
        <description><![CDATA[<p>Fresh bread. [&hellip;]</p> <p>The post Baker appeared first on Example.</p>]]></description>
        <pubDate>Mon, 28 Dec 2026 10:00:00 GMT</pubDate><category>Food</category>
        <media:thumbnail url="https://example.com/small.jpg" width="100"/><media:content url="https://example.com/big.jpg" medium="image" width="900"/></item>
        """)
        let story = FeedParser.stories(data, source: "Test").first
        XCTAssertEqual(story?.title, "Baker’s café & shop opens")
        XCTAssertEqual(story?.summary, "Fresh bread.…")
        XCTAssertEqual(story?.image, "https://example.com/big.jpg")
        XCTAssertEqual(story?.tags, ["Food"])
    }

    func testFullArticleOnlyWhenTheFeedCarriesIt() {
        let long = String(repeating: "A full sentence about the park. ", count: 10)
        let parts = ArticleReader.full("<figure>Caption</figure><p>\(long)</p><p>\(long)</p><p>The post Park appeared first on Example.</p>", summary: "Short", lead: nil)
        XCTAssertEqual(parts?.count, 2)
        XCTAssertEqual(parts?.first?.text.contains("Caption"), false)
        XCTAssertNil(ArticleReader.full("<p>Only an extract</p>", summary: "Only an extract", lead: nil))
        XCTAssertNil(ArticleReader.full("", summary: "Short", lead: nil))
    }

    func testLabelsAndRelatedStories() {
        XCTAssertEqual(Newsroom.label(story("Nottingham Forest win at home", "One", hours: 1)), "Forest")
        XCTAssertEqual(Newsroom.label(story("New restaurant opens", "One", hours: 1)), "Food")
        XCTAssertEqual(Newsroom.label(story("A quiet day", "One", hours: 1)), "Nottingham")
        let one = story("Tram delays in Beeston", "One", hours: 1), two = story("Tram delays clear", "Two", hours: 2), other = story("A quiet day", "Two", hours: 1)
        XCTAssertEqual(Newsroom.related(to: one, in: [one, two, other]).map(\.id), [two.id])
    }

    func testStorySavedByOldVersionStillLoads() throws {
        let old = "{\"title\":\"T\",\"summary\":\"\",\"link\":\"https://example.com\",\"date\":0,\"source\":\"S\",\"tags\":[],\"others\":[]}"
        XCTAssertNil(try JSONDecoder().decode(Story.self, from: Data(old.utf8)).body)
    }

    func testSkipsItemsWithNoDateOrUnsafeLink() {
        let data = feed("""
        <item><title>No date</title><link>https://example.com/a</link></item>
        <item><title>Bad link</title><link>javascript:alert(1)</link><pubDate>Mon, 28 Dec 2026 10:00:00 +0000</pubDate></item>
        """)
        XCTAssertTrue(FeedParser.stories(data, source: "Test").isEmpty)
    }

    func testBrokenFeedKeepsWhatItCouldRead() {
        let good = "<item><title>Fine</title><link>https://example.com/a</link><pubDate>Mon, 28 Dec 2026 10:00:00 +0000</pubDate></item>"
        let data = Data("<rss><channel>\(good)<item><title>Cut o".utf8)
        XCTAssertEqual(FeedParser.stories(data, source: "Test").map(\.title), ["Fine"])
        XCTAssertTrue(FeedParser.stories(Data("not a feed".utf8), source: "Test").isEmpty)
    }

    func testFutureDateIsNotNewerThanNow() {
        let data = feed("<item><title>Early</title><link>https://example.com/a</link><pubDate>Mon, 28 Dec 2099 10:00:00 +0000</pubDate></item>")
        XCTAssertEqual(FeedParser.stories(data, source: "Test", now: now).first?.date, now)
    }

    func testEmojiPictureIsIgnored() {
        XCTAssertEqual(Clean.firstImage("<img src=\"https://s.w.org/images/core/emoji/1.png\"><img class=\"x\" src=\"https://example.com/p.jpg\">"), "https://example.com/p.jpg")
    }

    func testEventsKeepRunningOnesAndDropFinishedOnes() {
        let data = feed("""
        <item><title>Running</title><link>https://example.com/r</link><xCal:start>8 Oct 2026</xCal:start><xCal:end>28 Feb 2027</xCal:end><xCal:location>Hall</xCal:location></item>
        <item><title>Over</title><link>https://example.com/o</link><xCal:start>1 Jan 2026</xCal:start><xCal:end>2 Jan 2026</xCal:end></item>
        """)
        let events = FeedParser.events(data, now: now)
        XCTAssertEqual(events.map(\.title), ["Running"])
        XCTAssertEqual(events.first?.venue, "Hall")
    }

    func testGroupsSameStoryFromDifferentSourcesOnly() {
        let grouped = Newsroom.group([
            story("Tram line closed for two weekends in Beeston", "One", hours: 1),
            story("Beeston tram line closed for two weekends", "Two", hours: 2),
            story("Library reopens after repairs", "Two", hours: 3)
        ])
        XCTAssertEqual(grouped.count, 2)
        XCTAssertEqual(grouped.first?.others.map(\.source), ["Two"])
        XCTAssertEqual(Newsroom.group([story("Tram line closed in Beeston", "One", hours: 1), story("Tram line closed in Beeston", "One", hours: 5)]).count, 2)
    }

    func testWordMatchingUsesWholeWords() {
        XCTAssertTrue(Newsroom.contains("Delays on the M1, police say", anyOf: ["M1"]))
        XCTAssertFalse(Newsroom.contains("The M11 is clear", anyOf: ["M1"]))
        XCTAssertFalse(Newsroom.forest.matches("Walks in Sherwood Forest"))
        XCTAssertFalse(Newsroom.contains("Anything", anyOf: ["", "  "]))
    }

    func testChosenAreaRisesAndMutedWordsGo() {
        let stories = [story("Shop opens in Newark", "One", hours: 1), story("Park opens in Clifton", "One", hours: 6)]
        XCTAssertEqual(Newsroom.forYou(stories, areas: ["Clifton"], topics: [], now: now).first?.title, "Park opens in Clifton")
        XCTAssertEqual(Newsroom.withoutMuted(stories, muted: ["newark"]).count, 1)
    }

    func testAppLinksOnlyOpenWebPages() {
        let link = "https://example.com/a?b=1&c=2"
        XCTAssertEqual(SafeLink.toApp(link).flatMap(SafeLink.fromApp)?.absoluteString, link)
        XCTAssertNil(SafeLink.fromApp(URL(string: "nottsnews://open?link=file:///etc/passwd")!))
    }

    func testSudokuHasOneAnswerAndRepeatsForTheDay() {
        for day in [0, 362, 400] {
            let puzzle = Sudoku(day: day)
            var grid = puzzle.clues
            XCTAssertEqual(Sudoku.count(&grid, limit: 2), 1)
            XCTAssertEqual(puzzle.clues, Sudoku(day: day).clues)
            for row in 0..<9 { XCTAssertEqual(Set(puzzle.solution[row * 9..<row * 9 + 9]).count, 9) }
        }
        XCTAssertNotEqual(Sudoku(day: 1).clues, Sudoku(day: 2).clues)
    }

    func testWordSearchContainsItsWords() {
        for day in 0..<60 {
            let puzzle = WordSearch(day: day)
            XCTAssertGreaterThanOrEqual(puzzle.words.count, 6)
            for word in puzzle.words {
                let cells = puzzle.places[word]!
                XCTAssertEqual(String(cells.map { puzzle.letters[$0] }), word)
                XCTAssertEqual(puzzle.word(from: cells.last!, to: cells.first!), word)
            }
        }
    }

    func testScrambleNeverShowsTheAnswer() {
        for day in 0..<60 {
            let clues = Scramble(day: day).clues
            XCTAssertEqual(clues.count, 5)
            for clue in clues {
                XCTAssertNotEqual(clue.answer, clue.mixed)
                XCTAssertEqual(clue.answer.sorted(), clue.mixed.sorted())
                XCTAssertTrue(Scramble.isRight(" \(clue.answer.lowercased()) ", clue))
            }
        }
    }
}
