import Foundation

/// The preview picture a page offers for link cards. Only that address is read; the article is not kept.
enum LinkPreview {
    static func image(in html: String, page: URL) -> String? {
        guard let tags = try? NSRegularExpression(pattern: "<meta\\s[^>]*>", options: .caseInsensitive) else { return nil }
        let head = String(html.prefix(300_000)), source = head as NSString
        var fallback: String?
        for match in tags.matches(in: head, range: NSRange(location: 0, length: source.length)) {
            let tag = source.substring(with: match.range)
            guard let name = value("property", tag) ?? value("name", tag), let content = value("content", tag) else { continue }
            guard let link = URL(string: Clean.entities(content), relativeTo: page)?.absoluteString, SafeLink.web(link) != nil else { continue }
            if name.lowercased() == "og:image" { return link }
            if name.lowercased() == "twitter:image", fallback == nil { fallback = link }
        }
        return fallback
    }

    private static func value(_ name: String, _ tag: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "\\s\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", options: .caseInsensitive),
              let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length)) else { return nil }
        let range = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
        return (tag as NSString).substring(with: range)
    }

    private static let session: URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 15
        options.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: options)
    }()

    static func find(_ link: String) async -> String? {
        guard let url = SafeLink.web(link), let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return image(in: String(decoding: data.prefix(400_000), as: UTF8.self), page: url)
    }
}

struct Weather: Codable, Equatable {
    let now: Int
    let high: Int
    let low: Int
    let rain: Int
    let code: Int

    static let address = "https://api.open-meteo.com/v1/forecast?latitude=52.95&longitude=-1.15&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max&forecast_days=1&timezone=Europe%2FLondon"

    static func read(_ data: Data) -> Weather? {
        struct Reply: Decodable {
            struct Current: Decodable { let temperature_2m: Double; let weather_code: Int }
            struct Daily: Decodable { let temperature_2m_max: [Double]; let temperature_2m_min: [Double]; let precipitation_probability_max: [Double?] }
            let current: Current
            let daily: Daily
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let high = reply.daily.temperature_2m_max.first, let low = reply.daily.temperature_2m_min.first else { return nil }
        return Weather(now: Int(reply.current.temperature_2m.rounded()), high: Int(high.rounded()), low: Int(low.rounded()),
                       rain: Int((reply.daily.precipitation_probability_max.first ?? nil) ?? 0), code: reply.current.weather_code)
    }

    var words: String {
        switch code {
        case 0: return "Clear"
        case 1, 2: return "Some cloud"
        case 3: return "Cloudy"
        case 45, 48: return "Foggy"
        case 51...57: return "Drizzle"
        case 61, 63, 80, 81: return "Rain"
        case 65, 82: return "Heavy rain"
        case 66, 67: return "Freezing rain"
        case 71...77, 85, 86: return "Snow"
        case 95...99: return "Thunderstorms"
        default: return "Weather"
        }
    }

    var symbol: String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61, 63, 80, 81: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 66, 67: return "cloud.sleet.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

enum MapSpots {
    static let all: [String: (Double, Double)] = [
        "City centre": (52.9536, -1.1505), "Arnold": (53.0050, -1.1270), "Basford": (52.9790, -1.1690), "Beeston": (52.9270, -1.2160),
        "Bulwell": (53.0010, -1.1960), "Carlton": (52.9660, -1.0880), "Clifton": (52.9040, -1.1890), "Hucknall": (53.0380, -1.2040),
        "Hyson Green": (52.9680, -1.1720), "Mansfield": (53.1440, -1.1960), "Mapperley": (52.9800, -1.1240), "Newark": (53.0770, -0.8090),
        "Radford": (52.9580, -1.1760), "Sneinton": (52.9500, -1.1290), "Stapleford": (52.9290, -1.2740), "West Bridgford": (52.9320, -1.1270),
        "Wollaton": (52.9540, -1.2200)
    ]
}

enum Briefing {
    /// What is read aloud for one story.
    static func words(_ story: Story, index: Int, count: Int, date: Date = Date()) -> String {
        var parts: [String] = []
        if index == 0 {
            let hour = Dates.london.component(.hour, from: date)
            parts.append("Good \(hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening"). Here is your Nottingham catch-up.")
        } else if index == count - 1, count > 2 { parts.append("And finally.") }
        parts.append(ended(story.title))
        if !story.summary.isEmpty { parts.append(ended(story.summary)) }
        return parts.joined(separator: " ")
    }

    private static func ended(_ text: String) -> String {
        guard let last = text.last else { return text }
        return ".!?…".contains(last) ? text : text + "."
    }

    static func minutes(_ stories: [Story]) -> Int {
        let count = stories.reduce(0) { $0 + ($1.title + " " + $1.summary).split(separator: " ").count + 6 }
        return max(1, Int((Double(count) / 160).rounded()))
    }
}

extension Newsroom {
    /// Fresh stories worth a notification: anything followed, or a story several sources are running.
    static func alerts(_ stories: [Story], known: Set<String>, follow: [Interest], now: Date = Date()) -> [Story] {
        stories.filter { story in
            !known.contains(story.id) && !story.others.contains { known.contains($0.link) }
                && now.timeIntervalSince(story.date) < 6 * 3600
                && (story.others.count >= 2 || follow.contains { $0.matches(story.searchText) })
        }
    }

    static func byArea(_ stories: [Story]) -> [(area: String, stories: [Story])] {
        areas.compactMap { area in
            let found = stories.filter { area.matches($0.searchText) }
            return found.isEmpty ? nil : (area.name, found)
        }
    }
}
