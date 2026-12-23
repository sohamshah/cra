import Foundation
import PDFKit

/// Asks a site for a page again, to read what it says: for a PDF the browser's viewer keeps to itself, and for pages
/// brought in from elsewhere with only their titles. It sends no cookies and keeps none, so a site sees a stranger, and
/// it asks each site for one page at a time.
public actor PageFetcher {
    public enum Outcome: Sendable { case read(PageReading), unreadable, slowDown }

    static let apart: TimeInterval = 4
    static let largest = 30_000_000
    private let session: URLSession
    private var next: [String: Date] = [:]
    private var refused: Set<String> = []

    public init() {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 60
        settings.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) Memex/1.0", "Accept-Language": "en;q=0.9, *;q=0.5"]
        session = URLSession(configuration: settings, delegate: Redirects(), delegateQueue: nil)
    }

    /// Whether a page may be asked for again without the user: it is public, and asking changes nothing.
    public static func mayAsk(for raw: String) -> Bool {
        guard let parts = URLComponents(string: raw), ["http", "https"].contains(parts.scheme?.lowercased() ?? ""), let host = parts.host?.lowercased(), isPublic(host),
              parts.user == nil, parts.port == nil, !needsBrowser.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return false }
        // An address may be a key, or a button: one with anything to say after its path is left alone, but for a plain number.
        if let query = parts.query, query.range(of: #"^(id|v|p|page)=\d+$"#, options: .regularExpression) == nil { return false }
        let path = parts.path.lowercased()
        if path.range(of: #"(^|[/_.-])(log[-_]?in|log[-_]?out|sign[-_]?in|sign[-_]?up|sign[-_]?out|auth|oauth2?|sso|account|settings|admin|unsubscribe|confirm|verify|activate|invite|reset|delete|remove|token|callback|checkout|cart|share|s)([/_.-]|$)"#, options: .regularExpression) != nil { return false }
        // A long run of random letters is a secret more often than a name.
        return !parts.path.split(separator: "/").contains { part in
            part.count >= 24 && !part.contains("-") && !part.contains("_") && !part.contains(".") && part.contains(where: \.isNumber) && part.contains(where: \.isLetter)
        }
    }

    /// Pages that say nothing without a script or an account.
    private static let needsBrowser = ["x.com", "twitter.com", "t.co", "youtube.com", "youtu.be", "google.com", "chatgpt.com", "openai.com", "claude.ai", "perplexity.ai", "notion.so", "figma.com", "slack.com",
                                       "discord.com", "facebook.com", "reddit.com", "tiktok.com", "spotify.com", "netflix.com", "sharepoint.com", "office.com", "live.com", "icloud.com", "vercel.app", "ngrok.io", "ngrok-free.app"]

    static func isPublic(_ host: String) -> Bool {
        guard host.contains("."), !host.contains(":"), !host.hasSuffix(".local"), !host.hasSuffix(".internal"), !host.hasSuffix(".localhost"), !host.hasSuffix(".test"), !host.hasSuffix(".lan"), !host.hasSuffix(".home.arpa") else { return false }
        return host.contains(where: { $0.isLetter })
    }

    /// arXiv keeps a host for programs, and a paper's abstract page says who wrote it and what it shows.
    static func arXivAbstract(_ raw: String) -> URL? {
        guard let found = raw.firstMatch(of: #/^https?://(?:www\.|export\.)?arxiv\.org/(?:abs|pdf|html)/(\d{4}\.\d{4,5})/#) else { return nil }
        return URL(string: "https://export.arxiv.org/abs/\(found.1)")
    }

    public func read(_ raw: String) async -> Outcome {
        guard Self.mayAsk(for: raw), let url = Self.arXivAbstract(raw) ?? URL(string: raw), let host = url.host else { return .unreadable }
        guard !refused.contains(host) else { return .slowDown }
        do {
            let (data, response) = try await get(url)
            switch response.statusCode {
            case 200..<300: break
            case 429, 503: refused.insert(host); return .slowDown
            default: return .unreadable
            }
            let type = response.mimeType?.lowercased() ?? ""
            if type == "application/pdf" { return PDFDocument(data: data).flatMap(PageText.pdf).map(Outcome.read) ?? .unreadable }
            guard type.contains("html") || type == "text/plain" || type == "text/markdown" else { return .unreadable }
            // A page that sent this one to its sign-in is that page, not this one.
            if let end = response.url, end.absoluteString != url.absoluteString, !Self.mayAsk(for: end.absoluteString) { return .unreadable }
            let source = String(data: data, encoding: Self.encoding(response, data)) ?? String(decoding: data, as: UTF8.self)
            guard type.contains("html") else { return .read(PageReading(text: String(source.prefix(PageText.longest)))) }
            guard var reading = PageText.html(source) else { return .unreadable }
            if Self.arXivAbstract(raw) != nil, !reading.about.isEmpty { reading.text = reading.about }
            // Said by a page that wants a script to run, or a wall in front of it.
            guard reading.text.count + reading.about.count > 150, reading.title.range(of: #"^(just a moment|attention required|access denied|404|page not found|not found|error)"#, options: [.regularExpression, .caseInsensitive]) == nil else { return .unreadable }
            return .read(reading)
        } catch { return .unreadable }
    }

    /// The words of a PDF the user has open.
    public func pdf(_ raw: String) async -> PageReading? {
        guard let url = URL(string: raw) else { return nil }
        if url.isFileURL { return PDFDocument(url: url).flatMap(PageText.pdf) }
        guard ["http", "https"].contains(url.scheme ?? ""), Self.isPublic(url.host ?? ""), let (data, response) = try? await get(url), response.statusCode == 200,
              var reading = PDFDocument(data: data).flatMap(PageText.pdf) else { return nil }
        if case .read(let abstract)? = Self.arXivAbstract(raw) == nil ? nil : await read(raw) {
            (reading.title, reading.about, reading.author) = (abstract.title, abstract.about, abstract.author)
        }
        return reading
    }

    private func get(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        let host = url.host ?? "", turn = max(Date(), next[host] ?? .distantPast)
        next[host] = turn.addingTimeInterval(Self.apart)
        if turn > Date() { try await Task.sleep(nanoseconds: UInt64(turn.timeIntervalSinceNow * 1e9)) }
        let (stream, response) = try await session.bytes(from: url)
        guard let response = response as? HTTPURLResponse, response.expectedContentLength < Self.largest else { stream.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        data.reserveCapacity(max(0, Int(response.expectedContentLength)))
        for try await byte in stream {
            data.append(byte)
            if data.count > Self.largest { stream.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
        }
        return (data, response)
    }

    private static func encoding(_ response: HTTPURLResponse, _ data: Data) -> String.Encoding {
        let head = String(decoding: data.prefix(1500), as: UTF8.self)
        let name = response.textEncodingName ?? head.firstMatch(of: #/charset=["']?([\w-]+)/#).map { String($0.1) } ?? "utf-8"
        let known = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        return known == kCFStringEncodingInvalidId ? .utf8 : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(known))
    }

    /// A public page may send its reader on to another, never into this network.
    private final class Redirects: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            PageFetcher.isPublic(request.url?.host?.lowercased() ?? "") ? request : nil
        }
    }
}

extension MemexStore {
    /// Pages known by their titles alone that may be asked for, those most likely to matter first.
    public func waitingForText(limit: Int) throws -> [(id: Int64, address: String)] {
        var found: [(Int64, String)] = [], hosts: [String: Int] = [:]
        while found.isEmpty {
            let rows = try db.rows("""
                SELECT id, address FROM pages WHERE words = 0 AND read_at IS NULL AND kind IN ('page', 'paper', 'code', 'pdf')
                ORDER BY starred DESC, kind = 'paper' DESC, visits DESC, last_seen DESC LIMIT 1000
                """)
            if rows.isEmpty { break }
            for row in rows where found.count < limit {
                let address = row.text("address")
                guard allowsText(address), PageFetcher.mayAsk(for: address), let host = PageAddress(address)?.host else { try skipText(page: row.int("id")); continue }
                // Different sites at a time: each is asked for one page every few seconds.
                guard hosts[host, default: 0] < max(1, limit / 4) else { continue }
                hosts[host, default: 0] += 1
                found.append((row.int("id"), address))
            }
        }
        return found
    }

    /// Not to be asked for again; a visit still reads it.
    public func skipText(page: Int64) throws { try db.run("UPDATE pages SET read_at = ? WHERE id = ?", Date(), page) }

    /// Reads up to `limit` pages that have no text yet. The number read and tried, both 0 when none are left.
    public func fillIn(_ limit: Int, with fetcher: PageFetcher) async throws -> (read: Int, tried: Int) {
        let pages = try waitingForText(limit: limit)
        var read = 0
        try await withThrowingTaskGroup(of: (Int64, String, PageFetcher.Outcome).self) { group in
            for page in pages { group.addTask { (page.id, page.address, await fetcher.read(page.address)) } }
            for try await (id, address, outcome) in group {
                switch outcome {
                case .read(let reading):
                    if try save(reading, address: address, at: Date()) { read += 1 } else { try skipText(page: id) }
                    if !reading.title.isEmpty { try nameIfNumbered(address, reading.title) }
                case .unreadable: try skipText(page: id)
                case .slowDown: break
                }
            }
        }
        return (read, pages.count)
    }

    /// A page known by its file's name or a paper's number takes the title it gives itself.
    public func nameIfNumbered(_ address: String, _ title: String) throws {
        guard let key = PageAddress(address)?.key, let known = try db.first("SELECT title FROM pages WHERE key = ?", key)?.text("title"), !title.isEmpty,
              known.isEmpty || known.range(of: #"^(\[?\d{4}\.\d{4,5}(v\d+)?\]?|\S+\.pdf|\S*/\S*)$"#, options: [.regularExpression, .caseInsensitive]) != nil else { return }
        try retitle(address: address, title: title)
    }
}
