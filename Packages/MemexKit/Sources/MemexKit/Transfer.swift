import Foundation

/// A page brought in from elsewhere, one JSON object a line. Only `url` is needed.
public struct ImportedPage: Codable, Sendable, Equatable {
    public var url: String
    public var title: String?
    /// ISO 8601 or seconds since 1970.
    public var firstSeen: Double?
    public var lastSeen: Double?
    public var visits: Int?
    public var space: String?
    public var folder: String?
    public var topic: String?
    public var source: String?
    public var starred: Bool?
    /// Set instead of `url` for a search.
    public var search: String?
    public var engine: String?

    public init(url: String, title: String? = nil, firstSeen: Double? = nil, lastSeen: Double? = nil, visits: Int? = nil, space: String? = nil,
                folder: String? = nil, topic: String? = nil, source: String? = nil, starred: Bool? = nil, search: String? = nil, engine: String? = nil) {
        (self.url, self.title, self.firstSeen, self.lastSeen, self.visits, self.space) = (url, title, firstSeen, lastSeen, visits, space)
        (self.folder, self.topic, self.source, self.starred, self.search, self.engine) = (folder, topic, source, starred, search, engine)
    }

    enum CodingKeys: String, CodingKey {
        case url, title, visits, space, folder, topic, source, starred, search, engine
        case firstSeen = "first_seen", lastSeen = "last_seen"
    }

    /// What Cra's history.json calls them.
    private enum HistoryKeys: String, CodingKey { case lastVisit, visitCount }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let history = try decoder.container(keyedBy: HistoryKeys.self)
        func moment<Key>(_ key: Key, in c: KeyedDecodingContainer<Key>) -> Double? {
            if let number = try? c.decodeIfPresent(Double.self, forKey: key) { return number }
            guard let text = try? c.decodeIfPresent(String.self, forKey: key) else { return nil }
            return MemexDates.parse(text)?.timeIntervalSince1970
        }
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title)
        (firstSeen, lastSeen) = (moment(.firstSeen, in: c), moment(.lastSeen, in: c) ?? moment(.lastVisit, in: history))
        visits = try c.decodeIfPresent(Int.self, forKey: .visits) ?? history.decodeIfPresent(Int.self, forKey: .visitCount)
        space = try c.decodeIfPresent(String.self, forKey: .space)
        folder = try c.decodeIfPresent(String.self, forKey: .folder)
        topic = try c.decodeIfPresent(String.self, forKey: .topic)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        starred = try c.decodeIfPresent(Bool.self, forKey: .starred)
        search = try c.decodeIfPresent(String.self, forKey: .search)
        engine = try c.decodeIfPresent(String.self, forKey: .engine)
    }
}

public enum MemexDates {
    public static func parse(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        let plain = DateFormatter()
        plain.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            plain.dateFormat = format
            if let date = plain.date(from: text) { return date }
        }
        return nil
    }
}

extension MemexStore {
    public struct ImportResult: Sendable, Equatable { public var added = 0, known = 0, keptOut = 0, searches = 0, unreadable = 0 }

    /// Brings pages in. Doing it again changes nothing: a page already here only gains what it lacked.
    public func bring(_ pages: [ImportedPage], from source: String, now: Date = Date()) throws -> ImportResult {
        var result = ImportResult()
        try db.transaction {
            for item in pages {
                let last = item.lastSeen ?? item.firstSeen ?? now.timeIntervalSince1970, first = min(item.firstSeen ?? last, last)
                if let query = item.search, !query.isEmpty {
                    let engine = item.engine ?? source
                    guard !isKeptOut(query) else { result.keptOut += 1; continue }
                    if try db.first("SELECT id FROM searches WHERE engine = ? AND query = ? AND visit IS NULL", engine, query) == nil {
                        try db.run("INSERT INTO searches(visit, engine, query, at, times) VALUES (NULL,?,?,?,?)", engine, query, last, max(1, item.visits ?? 1))
                        result.searches += 1
                    }
                    continue
                }
                guard let address = PageAddress(item.url) else { result.unreadable += 1; continue }
                guard allows(item.url), !isKeptOut(item.title ?? "") else { result.keptOut += 1; continue }
                let title = item.title ?? ""
                if let known = try db.first("SELECT id, title FROM pages WHERE key = ?", address.key) {
                    let id = known.int("id")
                    if known.text("title").isEmpty, !title.isEmpty { try setTitle(title, page: id) }
                    try db.run("""
                        UPDATE pages SET first_seen = min(first_seen, ?), last_seen = max(last_seen, ?), space = CASE WHEN space = '' THEN ? ELSE space END,
                            folder = CASE WHEN folder = '' THEN ? ELSE folder END, starred = max(starred, ?) WHERE id = ?
                        """, first, last, item.space ?? "", item.folder ?? "", item.starred ?? false, id)
                    result.known += 1
                    continue
                }
                try db.run("""
                    INSERT INTO pages(key, address, host, kind, title, first_seen, last_seen, visits, space, folder, source, starred) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)
                    """, address.key, item.url, address.host, address.kind.rawValue, title, first, last, max(0, item.visits ?? 0),
                    item.space ?? "", item.folder ?? "", item.source ?? source, item.starred ?? false)
                let id = db.lastInsertID
                // Another browser's sorting is for finding pages by, not a name they mention.
                try db.run("INSERT INTO documents(page, title, address, about) VALUES (?,?,?,?)", id, title, Self.addressWords(address.key),
                           [item.topic, item.folder, item.space].compactMap { $0 }.joined(separator: " "))
                result.added += 1
            }
        }
        return result
    }

    /// Reads a file of JSON lines, or Cra's history.json (one array). A line that can't be read is counted and passed over.
    public func bring(file: URL, from source: String) throws -> ImportResult {
        var total = ImportResult()
        var batch: [ImportedPage] = []
        let decoder = JSONDecoder()
        func flush() throws {
            let r = try bring(batch, from: source)
            total.added += r.added; total.known += r.known; total.keptOut += r.keptOut; total.searches += r.searches; total.unreadable += r.unreadable
            batch.removeAll(keepingCapacity: true)
        }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        if data.first(where: { !" \n\r\t".utf8.contains($0) }) == UInt8(ascii: "[") {
            batch = try decoder.decode([ImportedPage].self, from: data).map { page in
                guard page.search == nil, let asked = SearchAddress(page.url) else { return page }
                return ImportedPage(url: "", lastSeen: page.lastSeen, visits: page.visits, search: asked.query, engine: asked.engine)
            }
            try flush()
            return total
        }
        for line in data.split(separator: UInt8(ascii: "\n")) where !line.isEmpty {
            guard let page = try? decoder.decode(ImportedPage.self, from: line) else { total.unreadable += 1; continue }
            batch.append(page)
            if batch.count == 2000 { try flush() }
        }
        try flush()
        return total
    }
}

/// The graph as a folder of Markdown files that link to each other, for Obsidian or plain reading.
public struct MarkdownExport: Sendable {
    public struct Result: Sendable, Equatable { public var days = 0, pages = 0, entities = 0 }

    static func fileName(_ raw: String) -> String {
        let clean = raw.map { "/\\:*?\"<>|#^[]\n\r\t".contains($0) ? " " : $0 }.map(String.init).joined()
            .split(separator: " ").joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return clean.isEmpty ? "Untitled" : String(clean.prefix(90))
    }

    static func link(_ text: String) -> String { text.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")") }

    /// Writes pages read, starred or noted, the names on them and the days they were read on. Files it wrote before are replaced.
    public static func write(_ reader: MemexReader, to folder: URL, since: Date? = nil, now: Date = Date()) async throws -> Result {
        var result = Result()
        let files = FileManager.default
        for name in ["Days", "Pages", "Topics"] { try files.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true) }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let pages = try await reader.worthExporting(since: since)
        var names: [Int64: String] = [:], taken: Set<String> = []
        for page in pages {
            var name = fileName(page.displayTitle)
            if !taken.insert(name.lowercased()).inserted { name += " \(page.id)"; taken.insert(name.lowercased()) }
            names[page.id] = name
        }
        var entities: [Int64: (Entity, [Int64])] = [:]
        for page in pages {
            let mentions = try await reader.entities(page: page.id, limit: 10).filter { $0.pages > 1 }
            for entity in mentions { entities[entity.id, default: (entity, [])].1.append(page.id) }
            var text = "---\nurl: \"\(page.address.replacingOccurrences(of: "\"", with: "%22"))\"\nkind: \(page.kind.rawValue)\nfirst_seen: \(day.string(from: page.firstSeen))\nlast_seen: \(day.string(from: page.lastSeen))\nminutes: \(Int(page.seconds / 60))\nvisits: \(page.visits)\n---\n\n# \(page.displayTitle)\n\n[\(page.host)](\(page.address))\n"
            let about = page.summary.isEmpty ? page.about : page.summary
            if !about.isEmpty { text += "\n\(about)\n" }
            let notes = try await reader.notes(page: page.id)
            if !notes.isEmpty {
                text += "\n## Notes\n\n" + notes.map { note in
                    note.kind == .highlight ? note.text.split(separator: "\n").map { "> \($0)" }.joined(separator: "\n") : note.text
                }.joined(separator: "\n\n") + "\n"
            }
            if !mentions.isEmpty { text += "\nAbout: " + mentions.map { "[[\(fileName($0.name))]]" }.joined(separator: ", ") + "\n" }
            let related = try await reader.related(to: page.id, limit: 6).filter { names[$0.page.id] != nil }
            if !related.isEmpty { text += "\n## Related\n\n" + related.map { "- [[\(names[$0.page.id]!)]]" }.joined(separator: "\n") + "\n" }
            try text.write(to: folder.appendingPathComponent("Pages/\(names[page.id]!).md"), atomically: true, encoding: .utf8)
            result.pages += 1
        }
        for (entity, ids) in entities.values {
            let text = "# \(entity.name)\n\n\(entity.kind.rawValue.capitalized)\n\n" + ids.map { "- [[\(names[$0]!)]]" }.joined(separator: "\n") + "\n"
            try text.write(to: folder.appendingPathComponent("Topics/\(fileName(entity.name)).md"), atomically: true, encoding: .utf8)
            result.entities += 1
        }
        for date in try await reader.activeDays(since: since) {
            let summary = try await reader.day(date)
            guard !summary.trails.isEmpty else { continue }
            var text = "# \(day.string(from: date))\n\n"
            if let written = try await reader.journal(day: date) { text += written + "\n\n" }
            for trail in summary.trails.reversed() {
                text += "## \(link(trail.title))\n\n"
                for step in trail.steps where !step.page.kind.isPassing {
                    let target = names[step.page.id].map { "[[\($0)]]" } ?? "[\(link(step.page.displayTitle))](\(step.page.address))"
                    text += String(repeating: "  ", count: step.depth) + "- \(target)" + (step.seconds >= 60 ? " (\(Int(step.seconds / 60)) min)" : "") + "\n"
                }
                text += "\n"
            }
            try text.write(to: folder.appendingPathComponent("Days/\(day.string(from: date)).md"), atomically: true, encoding: .utf8)
            result.days += 1
        }
        return result
    }
}

extension MemexReader {
    func worthExporting(since: Date?) throws -> [PageRecord] {
        try db.rows("""
            SELECT \(PageRecord.columns) FROM pages p WHERE p.kind NOT IN ('search', 'home', 'mail') AND p.last_seen >= ?
                AND (p.seconds >= 45 OR p.starred = 1 OR EXISTS(SELECT 1 FROM notes n WHERE n.page = p.id)) ORDER BY p.last_seen DESC
            """, since ?? .distantPast).map(PageRecord.init)
    }

    func activeDays(since: Date?, calendar: Calendar = .current) throws -> [Date] {
        Set(try db.rows("SELECT at FROM visits WHERE at >= ? AND arrival <> 'imported'", since ?? .distantPast).compactMap { $0.date("at").map(calendar.startOfDay) }).sorted()
    }

    public static func dayName(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public func journal(day: Date) throws -> String? { try db.first("SELECT text FROM journal WHERE day = ?", Self.dayName(day))?.optionalText("text") }
}

extension MemexStore {
    public func write(journal text: String, day: Date, by writer: String) throws {
        try db.run("INSERT INTO journal(day, text, writer, at) VALUES (?,?,?,?) ON CONFLICT(day) DO UPDATE SET text = excluded.text, writer = excluded.writer, at = excluded.at",
                   MemexReader.dayName(day), text, writer, Date())
    }
}
