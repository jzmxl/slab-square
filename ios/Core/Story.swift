import Foundation

struct OtherSource: Codable, Hashable {
    let source: String
    let link: String
}

struct Story: Codable, Identifiable, Hashable {
    var id: String { link }
    let title: String
    let summary: String
    let link: String
    let image: String?
    let date: Date
    let source: String
    let tags: [String]
    var others: [OtherSource] = []
    /// Only set when the publisher puts the whole article in its feed.
    var body: [String]? = nil
    var blocks: [Block]? = nil
    var author: String? = nil
    var updated: Date? = nil

    var url: URL? { SafeLink.web(link) }
    var searchText: String { title + " " + summary + " " + tags.joined(separator: " ") }
}

struct LocalEvent: Codable, Identifiable, Hashable {
    var id: String { link }
    let title: String
    let summary: String
    let link: String
    let image: String?
    let venue: String
    let start: Date
    let end: Date

    var url: URL? { SafeLink.web(link) }
}

/// Only ordinary web addresses are ever opened, wherever the link came from.
enum SafeLink {
    static func web(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// Reads nottsnews://open?link=https://…
    static func fromApp(_ url: URL) -> URL? {
        guard url.scheme == "nottsnews", url.host == "open",
              let link = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "link" })?.value else { return nil }
        return web(link)
    }

    static func toApp(_ link: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "nottsnews"
        parts.host = "open"
        parts.queryItems = [URLQueryItem(name: "link", value: link)]
        return parts.url
    }
}

struct Feed: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case news, forest, events }
    var id: String { url }
    let name: String
    let url: String
    let kind: Kind

    /// The name shown on stories. A publisher's Forest feed shares its name.
    var source: String { name.components(separatedBy: ", Forest")[0] }
    /// Only the Post, plus events for What's on, until the person turns others on.
    var startsOn: Bool { kind == .events || source == "Nottinghamshire Live" }

    static let builtIn: [Feed] = [
        Feed(name: "Nottinghamshire Live", url: "https://www.nottinghampost.com/?service=rss", kind: .news),
        Feed(name: "BBC Nottingham", url: "https://feeds.bbci.co.uk/news/england/nottingham/rss.xml", kind: .news),
        Feed(name: "West Bridgford Wire", url: "https://westbridgfordwire.com/feed/", kind: .news),
        Feed(name: "My Nottingham News", url: "https://www.mynottinghamnews.co.uk/feed/", kind: .news),
        Feed(name: "Nottinghamshire Live, Forest", url: "https://www.nottinghampost.com/all-about/nottingham-forest-fc/?service=rss", kind: .forest),
        Feed(name: "BBC Sport, Forest", url: "https://feeds.bbci.co.uk/sport/football/teams/nottingham-forest/rss.xml", kind: .forest),
        Feed(name: "Visit Nottinghamshire", url: "https://www.visit-nottinghamshire.co.uk/feeds/rss/highlightedproducts/?channel=ENEVENRSS", kind: .events)
    ]
}
