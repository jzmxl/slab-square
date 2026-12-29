import Foundation

/// One piece of an article that arrived in a publisher's feed.
struct Block: Codable, Hashable {
    enum Kind: String, Codable { case paragraph, heading, quote, item, image }
    let kind: Kind
    /// The words, or an image's caption.
    var text: String
    var image: String?
}

/// Turns the article HTML inside a feed into blocks the app can draw itself.
enum ArticleReader {
    private static let dropped = "(?is)<(script|style|iframe|noscript|form|aside|nav|button)\\b[^>]*>.*?</\\1\\s*>|<!--.*?-->"
    private static let pieces = try? NSRegularExpression(pattern: "<[^>]+>|[^<]+")

    static func blocks(_ html: String) -> [Block] {
        guard let pieces else { return [] }
        let clean = html.replacingOccurrences(of: dropped, with: "", options: .regularExpression)
        let source = clean as NSString
        var out: [Block] = [], words = "", kind = Block.Kind.paragraph
        var quotes = 0, figures = 0, caption = false

        func flush() {
            let text = Clean.entities(words).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            words = ""
            guard !text.isEmpty, text.range(of: "^The post .* appeared first on ", options: .regularExpression) == nil else { return }
            if caption || figures > 0 {
                if let last = out.indices.last, out[last].kind == .image, out[last].text.isEmpty { out[last].text = text }
                return
            }
            out.append(Block(kind: quotes > 0 ? .quote : kind, text: text))
        }

        for match in pieces.matches(in: clean, range: NSRange(location: 0, length: source.length)) {
            let piece = source.substring(with: match.range)
            guard piece.hasPrefix("<") else { words += piece; continue }
            let closing = piece.hasPrefix("</")
            let name = piece.dropFirst(closing ? 2 : 1).prefix { $0.isLetter || $0.isNumber }.lowercased()
            switch name {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush(); kind = closing ? .paragraph : .heading
            case "p", "div":
                flush(); caption = !closing && piece.range(of: "class=[\"'][^\"']*caption", options: [.regularExpression, .caseInsensitive]) != nil
            case "li": flush(); kind = closing ? .paragraph : .item
            case "blockquote": flush(); quotes = max(0, quotes + (closing ? -1 : 1))
            case "figure": flush(); figures = max(0, figures + (closing ? -1 : 1))
            case "figcaption": flush(); caption = !closing
            case "ul", "ol", "tr", "section", "article": flush()
            case "br": words += " "
            case "img":
                if let link = Clean.firstImage(piece), piece.range(of: "(width|height)=[\"']?1[\"' ]", options: .regularExpression) == nil {
                    flush(); out.append(Block(kind: .image, text: "", image: link))
                }
            default: break
            }
        }
        flush()
        return out
    }

    /// The whole article, or nothing when the feed only carries an extract.
    static func full(_ html: String, summary short: String, lead: String?) -> [Block]? {
        guard !html.isEmpty else { return nil }
        var found = blocks(html)
        let words = found.filter { $0.kind != .image }
        let length = words.reduce(0) { $0 + $1.text.count }
        guard words.count > 1, length > 400, length > Clean.summary(short).count * 3 / 2,
              let last = words.last?.text, !last.hasSuffix("…"), !last.hasSuffix("[…]"), !last.hasSuffix("...") else { return nil }
        // The lead photo is already at the top of the page.
        if let lead, let first = found.firstIndex(where: { $0.kind == .image }), first < 2, same(found[first].image ?? "", lead) { found.remove(at: first) }
        return found
    }

    /// Treats resized copies of one photo as the same photo.
    static func same(_ a: String, _ b: String) -> Bool {
        func base(_ link: String) -> String {
            (link.components(separatedBy: "?").first ?? link).replacingOccurrences(of: "-\\d+x\\d+(?=\\.\\w+$)", with: "", options: .regularExpression)
        }
        return base(a) == base(b)
    }
}

/// How to reach a feed or API address a publisher has given the person.
struct Access: Codable, Equatable {
    var address: String
    var header: String
}

extension Fetch {
    /// Sends the key only to the host it was given for.
    private final class SameHost: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            request.url?.scheme == "https" && request.url?.host == task.originalRequest?.url?.host ? request : nil
        }
    }

    enum Problem: Error { case address, refused, server(Int) }

    static func licensed(_ access: Access, key: String) async throws -> Data {
        guard let url = SafeLink.web(access.address), url.scheme == "https" else { throw Problem.address }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        if !key.isEmpty { request.setValue(key, forHTTPHeaderField: access.header.isEmpty ? "Authorization" : access.header) }
        let (data, response) = try await URLSession.shared.data(for: request, delegate: SameHost())
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw Problem.refused }
        guard (200..<300).contains(code) else { throw Problem.server(code) }
        return data
    }
}
