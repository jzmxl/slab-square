import Foundation

/// Reads RSS into plain items. Broken feeds give back whatever was readable.
final class FeedParser: NSObject, XMLParserDelegate {
    struct Item {
        var title = "", link = "", summary = "", body = "", date = ""
        var start = "", end = "", venue = ""
        var image: String?
        var imageWidth = -1
        var tags: [String] = []
    }

    private(set) var items: [Item] = []
    private var current: Item?
    private var text = ""

    static func parse(_ data: Data) -> [Item] {
        let reader = FeedParser()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        parser.parse()
        return reader.items
    }

    static func stories(_ data: Data, source: String, now: Date = Date()) -> [Story] {
        parse(data).compactMap { item in
            let title = Clean.text(item.title)
            guard !title.isEmpty, SafeLink.web(item.link) != nil, let date = Dates.feed(item.date) else { return nil }
            return Story(title: title,
                         summary: Clean.summary(item.summary),
                         link: item.link.trimmingCharacters(in: .whitespacesAndNewlines),
                         image: item.image ?? Clean.firstImage(item.summary) ?? Clean.firstImage(item.body),
                         date: min(date, now),
                         source: source,
                         tags: item.tags,
                         body: Clean.article(item.body, summary: item.summary))
        }
    }

    static func events(_ data: Data, now: Date = Date()) -> [LocalEvent] {
        let today = Dates.london.startOfDay(for: now)
        return parse(data).compactMap { item -> LocalEvent? in
            let title = Clean.text(item.title)
            guard !title.isEmpty, SafeLink.web(item.link) != nil, let start = Dates.event(item.start) else { return nil }
            let end = max(Dates.event(item.end) ?? start, start)
            guard end >= today else { return nil }
            return LocalEvent(title: title,
                              summary: Clean.summary(item.summary),
                              link: item.link.trimmingCharacters(in: .whitespacesAndNewlines),
                              image: item.image ?? Clean.firstImage(item.summary),
                              venue: Clean.text(item.venue),
                              start: start, end: end)
        }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        text = ""
        if name == "item" { current = Item(); return }
        guard current != nil else { return }
        switch name {
        case "media:content", "media:thumbnail", "enclosure":
            let type = attributes["type"] ?? attributes["medium"] ?? "image"
            guard type.hasPrefix("image"), let url = attributes["url"], SafeLink.web(url) != nil else { return }
            let width = Int(attributes["width"] ?? "") ?? 0
            if width > (current?.imageWidth ?? -1) {
                current?.image = url
                current?.imageWidth = width
            }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        text += String(decoding: block, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        defer { text = "" }
        guard current != nil else { return }
        switch name {
        case "item":
            if let item = current { items.append(item) }
            current = nil
        case "title": current?.title = text
        case "link": current?.link = text
        case "description": current?.summary = text
        case "content:encoded": current?.body = text
        case "pubDate": current?.date = text
        case "category":
            let tag = Clean.text(text)
            if !tag.isEmpty { current?.tags.append(tag) }
        case "xCal:start": current?.start = text
        case "xCal:end": current?.end = text
        case "xCal:location": current?.venue = text
        default: break
        }
    }
}

enum Dates {
    static let zone = TimeZone(identifier: "Europe/London") ?? .current
    static var london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }()

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = format
        return f
    }

    static func feed(_ text: String) -> Date? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd MMM yyyy HH:mm Z"] {
            if let date = formatter(format).date(from: clean) { return date }
        }
        return ISO8601DateFormatter().date(from: clean)
    }

    static func event(_ text: String) -> Date? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for format in ["d MMM yyyy", "d MMMM yyyy", "yyyy-MM-dd"] {
            if let date = formatter(format).date(from: clean) { return date }
        }
        return nil
    }

    static func day(_ date: Date) -> String { formatter("EEE d MMM").string(from: date) }
}

enum Clean {
    private static let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
                                "pound": "£", "ndash": "–", "mdash": "—", "hellip": "…",
                                "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "eacute": "é"]

    static func entities(_ text: String) -> String {
        guard text.contains("&"), let regex = try? NSRegularExpression(pattern: "&(#x?[0-9A-Fa-f]+|[A-Za-z]+);") else { return text }
        let source = text as NSString
        var out = "", last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            out += source.substring(with: NSRange(location: last, length: match.range.location - last))
            let whole = source.substring(with: match.range)
            let code = source.substring(with: match.range(at: 1))
            var value: String?
            if code.hasPrefix("#") {
                let digits = code.dropFirst()
                let isHex = digits.lowercased().hasPrefix("x")
                if let number = UInt32(isHex ? digits.dropFirst() : digits, radix: isHex ? 16 : 10),
                   let scalar = Unicode.Scalar(number) { value = String(Character(scalar)) }
            } else { value = named[code] }
            out += value ?? whole
            last = match.range.location + match.range.length
        }
        return out + source.substring(from: last)
    }

    static func text(_ html: String) -> String {
        let bare = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return entities(entities(bare))
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func summary(_ html: String) -> String {
        var out = text(html)
        if let tail = out.range(of: "The post .* appeared first on .*$", options: .regularExpression) {
            out.removeSubrange(tail)
        }
        return out.replacingOccurrences(of: "\\s*\\[(…|\\.\\.\\.)\\]", with: "…", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The article's paragraphs, or nothing when the feed only carries an extract.
    static func article(_ html: String, summary short: String) -> [String]? {
        guard !html.isEmpty else { return nil }
        let bare = html.replacingOccurrences(of: "(?is)<(script|style|figure|iframe)[^>]*>.*?</\\1>", with: "", options: .regularExpression)
        let marked = bare.replacingOccurrences(of: "(?i)</(p|li|h[1-6]|div|blockquote)>|<br\\s*/?>", with: "\u{1}", options: .regularExpression)
        let parts = marked.components(separatedBy: "\u{1}").map(summary).filter { !$0.isEmpty }
        let length = parts.reduce(0) { $0 + $1.count }
        guard parts.count > 1, length > 400, length > summary(short).count * 3 / 2,
              parts.last?.hasSuffix("…") == false else { return nil }
        return parts
    }

    static func firstImage(_ html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<img[^>]+src=[\"']([^\"']+)[\"']", options: .caseInsensitive) else { return nil }
        let source = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: source.length)) {
            let link = entities(source.substring(with: match.range(at: 1)))
            // Emoji pictures and tracking dots are not story photos.
            if SafeLink.web(link) != nil, !link.contains("emoji"), !link.contains("s.w.org") { return link }
        }
        return nil
    }
}
