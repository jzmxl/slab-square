import Foundation

struct Interest: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let words: [String]

    func matches(_ text: String) -> Bool { Newsroom.contains(text, anyOf: words) }
}

/// Sorting, grouping and filtering. No screens and no network, so it can all be tested.
enum Newsroom {
    static let areas: [Interest] = [
        Interest(name: "City centre", words: ["city centre", "Old Market Square", "Lace Market", "Hockley", "Victoria Centre", "Broadmarsh"]),
        Interest(name: "Arnold", words: ["Arnold", "Daybrook"]),
        Interest(name: "Basford", words: ["Basford"]),
        Interest(name: "Beeston", words: ["Beeston", "Chilwell"]),
        Interest(name: "Bulwell", words: ["Bulwell"]),
        Interest(name: "Carlton", words: ["Carlton", "Netherfield", "Gedling"]),
        Interest(name: "Clifton", words: ["Clifton"]),
        Interest(name: "Hucknall", words: ["Hucknall"]),
        Interest(name: "Hyson Green", words: ["Hyson Green", "Forest Fields"]),
        Interest(name: "Mansfield", words: ["Mansfield"]),
        Interest(name: "Mapperley", words: ["Mapperley", "St Ann's", "St Ann’s"]),
        Interest(name: "Newark", words: ["Newark"]),
        Interest(name: "Radford", words: ["Radford", "Lenton"]),
        Interest(name: "Sneinton", words: ["Sneinton"]),
        Interest(name: "Stapleford", words: ["Stapleford", "Long Eaton"]),
        Interest(name: "West Bridgford", words: ["West Bridgford", "Rushcliffe", "Trent Bridge"]),
        Interest(name: "Wollaton", words: ["Wollaton"])
    ]

    static let traffic = Interest(name: "Traffic", words: ["traffic", "roadworks", "road closed", "road closure", "ring road", "crash", "collision", "tram", "trams", "buses", "delays", "M1", "A52", "A46", "A60", "A453", "A610"])
    static let food = Interest(name: "Food", words: ["restaurant", "restaurants", "cafe", "café", "bakery", "takeaway", "food", "menu", "chef", "street food", "hygiene rating"])
    static let topics: [Interest] = [
        traffic, food,
        Interest(name: "Council", words: ["council", "councillor", "councillors", "council tax", "planning application"]),
        Interest(name: "Crime", words: ["police", "court", "jailed", "arrested", "stolen", "charged"]),
        Interest(name: "Health", words: ["hospital", "NHS", "GP", "clinic", "QMC"]),
        Interest(name: "Schools", words: ["school", "schools", "pupils", "college", "university", "Ofsted"]),
        Interest(name: "Weather", words: ["weather", "snow", "flood", "flooding", "Met Office", "storm"])
    ]
    static let goingOut = Interest(name: "Going out", words: ["festival", "gig", "concert", "theatre", "exhibition", "what's on", "what’s on", "things to do", "fireworks", "light night", "comedy"])
    static let forest = Interest(name: "Forest", words: ["Nottingham Forest", "NFFC", "City Ground", "The Reds"])

    static func contains(_ text: String, anyOf words: [String]) -> Bool {
        words.contains { word in
            let clean = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return false }
            var from = text.startIndex
            while let hit = text.range(of: clean, options: .caseInsensitive, range: from..<text.endIndex) {
                let before = hit.lowerBound == text.startIndex ? nil : text[text.index(before: hit.lowerBound)]
                let after = hit.upperBound == text.endIndex ? nil : text[hit.upperBound]
                if ![before, after].contains(where: { $0.map { $0.isLetter || $0.isNumber } ?? false }) { return true }
                from = hit.upperBound
            }
            return false
        }
    }

    static func withoutMuted(_ stories: [Story], muted: [String]) -> [Story] {
        muted.isEmpty ? stories : stories.filter { !contains($0.searchText, anyOf: muted) }
    }

    private static let filler: Set<String> = ["the", "a", "an", "and", "of", "to", "in", "on", "at", "for", "as", "is", "are", "was", "by",
                                             "with", "from", "after", "over", "its", "it", "be", "has", "have", "new", "nottingham", "nottinghamshire"]

    static func keywords(_ title: String) -> Set<String> {
        Set(title.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 && !filler.contains($0) })
    }

    /// Joins the same story from different sources. The newest version leads.
    static func group(_ stories: [Story]) -> [Story] {
        var seen = Set<String>()
        let ordered = stories.sorted { ($0.date, $0.blocks == nil ? 0 : 1, $0.link) > ($1.date, $1.blocks == nil ? 0 : 1, $1.link) }.filter { seen.insert($0.link).inserted }
        var out: [Story] = []
        var words: [Set<String>] = []
        for story in ordered {
            let mine = keywords(story.title)
            let match = out.indices.first { index in
                let lead = out[index]
                guard lead.source != story.source, !lead.others.contains(where: { $0.source == story.source }),
                      lead.date.timeIntervalSince(story.date) < 36 * 3600 else { return false }
                let shared = mine.intersection(words[index]).count
                let total = mine.union(words[index]).count
                return shared >= 3 && Double(shared) / Double(max(total, 1)) >= 0.5
            }
            if let match {
                out[match].others.append(OtherSource(source: story.source, link: story.link))
            } else {
                out.append(story)
                words.append(mine)
            }
        }
        return out
    }

    /// Newest first, with stories about chosen areas and topics moved up as if they were fresher.
    static func forYou(_ stories: [Story], areas: Set<String>, topics: Set<String>, now: Date = Date()) -> [Story] {
        let mine = Newsroom.areas.filter { areas.contains($0.name) }
        let liked = Newsroom.topics.filter { topics.contains($0.name) }
        func age(_ story: Story) -> Double {
            var hours = now.timeIntervalSince(story.date) / 3600
            if mine.contains(where: { $0.matches(story.searchText) }) { hours -= 12 }
            if liked.contains(where: { $0.matches(story.searchText) }) { hours -= 6 }
            hours -= Double(min(story.others.count, 3)) * 2
            return hours
        }
        return stories.map { ($0, age($0)) }.sorted { $0.1 < $1.1 }.map { $0.0 }
    }

    /// What everyone is covering, freshest first. Stories with a picture get a small lift.
    static func top(_ stories: [Story], now: Date = Date()) -> [Story] {
        func age(_ story: Story) -> Double {
            now.timeIntervalSince(story.date) / 3600 - Double(min(story.others.count, 3)) * 4 - (story.image == nil ? 0 : 3)
        }
        return stories.map { ($0, age($0)) }.sorted { $0.1 < $1.1 }.map { $0.0 }
    }

    /// The label shown on a story's tile.
    static func label(_ story: Story) -> String {
        let head = story.title + " " + story.tags.joined(separator: " ")
        if forest.matches(head) { return "Forest" }
        if let topic = topics.first(where: { $0.matches(head) }) { return topic.name }
        if let area = areas.first(where: { $0.matches(story.searchText) }) { return area.name }
        return topics.first { $0.matches(story.summary) }?.name ?? "Nottingham"
    }

    static func related(to story: Story, in stories: [Story]) -> [Story] {
        let mine = label(story), words = keywords(story.title)
        return stories.filter { $0.id != story.id }
            .map { ($0, keywords($0.title).intersection(words).count * 2 + (label($0) == mine ? 3 : 0)) }
            .filter { $0.1 > 2 }.sorted { ($0.1, $0.0.date) > ($1.1, $1.0.date) }.prefix(6).map { $0.0 }
    }

    static func inAreas(_ stories: [Story], _ names: Set<String>) -> [Story] {
        let chosen = areas.filter { names.contains($0.name) }
        return stories.filter { story in chosen.contains { $0.matches(story.searchText) } }
    }
}

enum Fetch {
    static func data(_ address: String) async throws -> Data {
        guard let url = SafeLink.web(address), url.scheme == "https" else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20)
        request.setValue("application/rss+xml, application/xml, text/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return data
    }
}
