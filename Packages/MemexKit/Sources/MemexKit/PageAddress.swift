import Foundation

/// What an address is, before anything of the page is read.
public enum PageKind: String, Codable, CaseIterable, Sendable {
    case page, search, code, paper, video, document, conversation, artifact, social, mail, pdf, file, home

    /// Pages that are an answer to a question or a doorway, not something read.
    public var isPassing: Bool { self == .search || self == .home }
}

/// An address as the graph knows it. Two addresses of one page (`www.`, tracking parameters, a trailing slash, a
/// fragment) have the same `key`; it matches the key the arc_scripts store uses, so links imported from there and pages
/// visited here are one record.
public struct PageAddress: Hashable, Sendable {
    public let key: String
    public let host: String
    public let kind: PageKind

    static let trackingParameters: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id", "utm_name", "utm_reader",
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "yclid", "twclid", "igshid", "igsh", "mc_cid", "mc_eid",
        "ref_src", "ref_url", "cmpid", "s_kwcid", "msclkid", "_hsenc", "_hsmi", "__hstc", "__hssc", "__hsfp",
        "hsctatracking", "vero_id", "oly_enc_id", "oly_anon_id", "_ga", "_gl", "mkt_tok", "trk", "trkcampaign", "srsltid",
    ]
    /// Parameters a search engine adds beside the question itself.
    private static let searchNoise: Set<String> = [
        "sca_esv", "sca_upv", "ei", "ved", "uact", "oq", "gs_lcrp", "gs_lp", "sclient", "source", "sourceid", "ie", "oe",
        "client", "rlz", "aqs", "sxsrf", "iflsig", "biw", "bih", "dpr", "form", "cvid", "pq", "sc", "sk", "ghsh", "ghacc",
        "ghpl", "hl", "gl", "newwindow", "fbs", "udm", "ia", "atb", "t", "sei", "mstk", "csuir",
    ]

    /// nil for what is never a page to remember (a browser's own page, an extension's, a blob).
    private static let separators = [" - ", " | ", " · ", " — ", " – ", " • ", " :: "]
    /// Names sites go by that aren't in their addresses.
    private static let nicknames: Set<String> = ["hacker news", "paper page", "x"]

    /// A title without its site's name at either end: "Gnosticism - Wikipedia" is about Gnosticism.
    public static func subject(of title: String, host: String) -> String {
        let labels = host.lowercased().split(separator: ".").dropLast().map(String.init).filter { $0.count > 2 && $0 != "www" }
        func isSite(_ part: Substring) -> Bool {
            let words = part.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            guard !words.isEmpty, words.count < 6 else { return false }
            if nicknames.contains(words.joined(separator: " ")) { return true }
            let joined = words.joined()
            return labels.contains { $0 == joined || (joined.count > 3 && $0.contains(joined)) || (joined.count < 24 && joined.contains($0)) }
        }
        var rest = title[...]
        while let cut = separators.compactMap({ rest.range(of: $0, options: .backwards) }).max(by: { $0.lowerBound < $1.lowerBound }), isSite(rest[cut.upperBound...]) { rest = rest[..<cut.lowerBound] }
        if let cut = separators.compactMap({ rest.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }), isSite(rest[..<cut.lowerBound]) { rest = rest[cut.upperBound...] }
        let left = rest.trimmingCharacters(in: .whitespaces)
        return left.isEmpty ? title : left
    }

    /// Hosts that only pass a link on.
    public static func isShortener(_ host: String) -> Bool { shorteners.contains(host) }
    private static let shorteners: Set<String> = ["t.co", "bit.ly", "lnkd.in", "goo.gl", "tinyurl.com", "ow.ly", "buff.ly", "is.gd", "dub.sh", "rebrand.ly", "youtu.be", "shorturl.at"]

    public init?(_ raw: String) {
        guard var parts = URLComponents(string: raw), let scheme = parts.scheme?.lowercased() else { return nil }
        if scheme == "file" {
            let path = parts.path
            guard !path.isEmpty, !path.hasSuffix("/") else { return nil }
            parts.fragment = nil
            parts.query = nil
            key = "file://" + parts.percentEncodedPath
            host = "artifacts.local"
            let ext = (path as NSString).pathExtension.lowercased()
            kind = ["html", "htm"].contains(ext) ? .artifact : ext == "pdf" ? .pdf : .file
            return
        }
        guard scheme == "http" || scheme == "https", var host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        guard !host.isEmpty else { return nil }
        let kind = Self.kind(host: host, parts: parts)
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        if path.isEmpty { path = "/" }
        var query = ""
        if let items = parts.percentEncodedQueryItems {
            let kept = items.filter {
                let name = $0.name.lowercased()
                return !Self.trackingParameters.contains(name) && !(kind == .search && Self.searchNoise.contains(name))
            }
            query = kept.map { item in item.value.map { "\(item.name)=\($0)" } ?? "\(item.name)=" }.joined(separator: "&")
        }
        // An app that keeps its place in the fragment (#/inbox, #!/page) has a page per fragment.
        let fragment = parts.percentEncodedFragment.flatMap { $0.hasPrefix("/") || $0.hasPrefix("!") ? $0 : nil }
        let port = parts.port.flatMap { ($0 == 80 && scheme == "http") || ($0 == 443 && scheme == "https") ? nil : ":\($0)" } ?? ""
        key = "\(scheme)://\(host)\(port)\(path)" + (query.isEmpty ? "" : "?\(query)") + (fragment.map { "#\($0)" } ?? "")
        self.host = host
        self.kind = kind
    }

    private static func isHost(_ host: String, _ site: String) -> Bool { host == site || host.hasSuffix(".\(site)") }

    static func kind(host: String, parts: URLComponents) -> PageKind {
        let path = parts.path.lowercased()
        if SearchAddress(host: host, parts: parts) != nil { return .search }
        if path.hasSuffix(".pdf") || path.hasPrefix("/pdf/") && isHost(host, "arxiv.org") { return .paper.ifPaper(host) }
        let segments = path.split(separator: "/")
        switch host {
        case _ where isHost(host, "arxiv.org") || host == "openreview.net" || host == "alphaxiv.org" || host == "aclanthology.org"
            || host == "papers.nips.cc" || host == "proceedings.neurips.cc":
            return segments.count >= 2 || path == "/forum" ? .paper : .page
        case _ where host == "huggingface.co" && segments.first == "papers" && segments.count >= 2: return .paper
        case "github.com", "gitlab.com", "bitbucket.org": return segments.count >= 2 ? .code : .page
        case "gist.github.com", "raw.githubusercontent.com", "github.dev", "pypi.org", "npmjs.com", "crates.io": return .code
        case _ where host == "youtu.be" || isHost(host, "youtube.com") && ["watch", "shorts", "live"].contains(segments.first.map(String.init)),
             _ where host == "vimeo.com" && !segments.isEmpty: return .video
        case "claude.ai":
            if path.contains("/artifact") || parts.query?.contains("artifact=") == true { return .artifact }
            return segments.first == "chat" || segments.first == "share" || segments.first == "project" ? .conversation : .page
        case "chatgpt.com", "chat.openai.com": return segments.count >= 2 ? .conversation : .page
        case "gemini.google.com", "grok.com", "perplexity.ai", "poe.com": return segments.count >= 2 ? .conversation : .page
        case "docs.google.com", "drive.google.com", "notion.so", "app.notion.com", "coda.io", "quip.com", "paper.dropbox.com", "figma.com":
            return segments.isEmpty ? .page : .document
        case _ where host.hasSuffix(".notion.site"), _ where host.hasSuffix(".sharepoint.com"): return .document
        case "mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "mail.yahoo.com", "app.fastmail.com",
             "mail.proton.me", "mail.superhuman.com": return .mail
        case "x.com", "twitter.com", "reddit.com", "old.reddit.com", "news.ycombinator.com", "linkedin.com", "bsky.app", "threads.net",
             "threads.com", "lobste.rs", "mastodon.social", "facebook.com", "instagram.com":
            return .social
        default: break
        }
        if segments.isEmpty, parts.query == nil { return .home }
        return .page
    }
}

private extension PageKind {
    func ifPaper(_ host: String) -> PageKind { host.hasSuffix("arxiv.org") || host == "openreview.net" ? .paper : .pdf }
}

/// A question asked of a search engine, or of a site's own search, read from its address.
public struct SearchAddress: Equatable, Sendable {
    public let engine: String
    public let query: String

    public init?(_ raw: String) {
        guard let parts = URLComponents(string: raw), var host = parts.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        self.init(host: host, parts: parts)
    }

    init?(host: String, parts: URLComponents) {
        let path = parts.path.lowercased()
        func value(_ name: String) -> String? {
            // A plus is a space in a form's query, which URLComponents leaves as it is.
            guard let raw = parts.percentEncodedQueryItems?.first(where: { $0.name == name })?.value else { return nil }
            let text = raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? raw
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        let found: (String, String?)? = switch host {
        case _ where host == "google.com" || host.hasPrefix("google.") && host.split(separator: ".").count <= 3:
            path == "/search" || path == "/webhp" ? ("Google", value("q")) : nil
        case "scholar.google.com": path == "/scholar" ? ("Google Scholar", value("q")) : nil
        case "bing.com": path == "/search" ? ("Bing", value("q")) : nil
        case "duckduckgo.com": ("DuckDuckGo", value("q"))
        case "kagi.com": path == "/search" ? ("Kagi", value("q")) : nil
        case "search.brave.com": path == "/search" ? ("Brave", value("q")) : nil
        case "ecosia.org": path == "/search" ? ("Ecosia", value("q")) : nil
        case "startpage.com": ("Startpage", value("query"))
        case "perplexity.ai": path == "/search" || path == "/search/new" ? ("Perplexity", value("q")) : nil
        case "chatgpt.com": path == "/" || path.isEmpty ? ("ChatGPT", value("q") ?? value("prompt")) : nil
        case "claude.ai": path == "/new" ? ("Claude", value("q")) : nil
        case "youtube.com": path == "/results" ? ("YouTube", value("search_query")) : nil
        case "github.com": path == "/search" ? ("GitHub", value("q")) : nil
        case "x.com", "twitter.com": path == "/search" ? ("X", value("q")) : nil
        case "reddit.com": path.hasSuffix("/search") || path.hasSuffix("/search/") ? ("Reddit", value("q")) : nil
        case "hn.algolia.com": ("Hacker News", value("q") ?? value("query"))
        case "arxiv.org": path.hasPrefix("/search") ? ("arXiv", value("query")) : nil
        case "en.wikipedia.org": path == "/w/index.php" ? ("Wikipedia", value("search")) : nil
        case "amazon.com": path == "/s" ? ("Amazon", value("k")) : nil
        case "stackoverflow.com": path == "/search" ? ("Stack Overflow", value("q")) : nil
        case "huggingface.co": path == "/models" || path == "/datasets" || path == "/search/full-text" ? ("Hugging Face", value("search") ?? value("q")) : nil
        default: nil
        }
        guard let found, let query = found.1 else { return nil }
        (engine, self.query) = (found.0, query)
    }
}
