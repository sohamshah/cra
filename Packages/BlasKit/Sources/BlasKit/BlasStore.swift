import CryptoKit
import Foundation

/// The knowledge graph on disk, and the only writer to it. What is recorded is never taken back, except by `forget`.
public actor BlasStore {
    public nonisolated let path: String
    let db: SQLite
    private var rules: CompiledRules

    public init(path: String, rules: PrivacyRules = PrivacyRules()) throws {
        self.path = path
        self.rules = CompiledRules(rules)
        let folder = (path as NSString).deletingLastPathComponent
        if path != ":memory:" {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            // Before SQLite opens it: the -wal and -shm files beside it take its mode.
            if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            for file in [path, path + "-wal", path + "-shm"] { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file) }
        }
        db = try SQLite(path: path)
        try Schema.migrate(db)
    }

    public func use(rules: PrivacyRules) { self.rules = CompiledRules(rules) }
    public func close() { db.close() }

    func allows(_ address: String) -> Bool { rules.remembering(address) != .never }
    func allowsText(_ address: String) -> Bool { rules.remembering(address) == .everything }
    func isKeptOut(_ text: String) -> Bool { rules.keepsOut(text: text) }

    // MARK: Visits

    public struct NewVisit: Sendable, Equatable {
        public var id: Int64
        public var address: String
        public var title: String
        public var at: Date
        public var arrival: Arrival
        public var from: Int64?
        public var tab: String
        public var space: String
        public var folder: String
        public var profile: String

        public init(id: Int64, address: String, title: String, at: Date, arrival: Arrival, from: Int64? = nil,
                    tab: String = "", space: String = "", folder: String = "", profile: String = "") {
            (self.id, self.address, self.title, self.at, self.arrival, self.from) = (id, address, title, at, arrival, from)
            (self.tab, self.space, self.folder, self.profile) = (tab, space, folder, profile)
        }
    }

    /// Records a visit and returns its page, nil when the rules keep it out.
    @discardableResult
    public func record(_ visit: NewVisit) throws -> Int64? {
        guard rules.remembering(visit.address) != .never, !rules.keepsOut(text: visit.title), let address = PageAddress(visit.address) else { return nil }
        if let search = SearchAddress(visit.address), rules.keepsOut(text: search.query) { return nil }
        return try db.transaction {
            let page = try upsertPage(address, raw: visit.address, title: visit.title, at: visit.at, space: visit.space, folder: visit.folder, source: "browsed")
            try db.run("""
                INSERT OR IGNORE INTO visits(id, page, address, at, arrival, from_visit, tab, space, profile) VALUES (?,?,?,?,?,?,?,?,?)
                """, visit.id, page, visit.address, visit.at, visit.arrival.rawValue, visit.from, visit.tab, visit.space, visit.profile)
            try db.run("UPDATE pages SET visits = visits + 1, last_seen = max(last_seen, ?), first_seen = min(first_seen, ?) WHERE id = ?", visit.at, visit.at, page)
            if let search = SearchAddress(visit.address) {
                try db.run("INSERT INTO searches(visit, engine, query, at) VALUES (?,?,?,?)", visit.id, search.engine, search.query, visit.at)
            }
            return page
        }
    }

    private func upsertPage(_ address: PageAddress, raw: String, title: String, at: Date, space: String, folder: String, source: String) throws -> Int64 {
        if let known = try db.first("SELECT id, title FROM pages WHERE key = ?", address.key) {
            let id = known.int("id")
            if Self.improves(title, on: known.text("title"), address: raw) { try setTitle(title, page: id) }
            if !space.isEmpty { try db.run("UPDATE pages SET space = ?, folder = ? WHERE id = ?", space, folder, id) }
            return id
        }
        try db.run("""
            INSERT INTO pages(key, address, host, kind, title, first_seen, last_seen, space, folder, source) VALUES (?,?,?,?,?,?,?,?,?,?)
            """, address.key, raw, address.host, address.kind.rawValue, title, at, at, space, folder, source)
        let id = db.lastInsertID
        try db.run("INSERT INTO documents(page, title, address) VALUES (?,?,?)", id, title, Self.addressWords(address.key))
        return id
    }

    /// An address as words: `github.com/karpathy/nanoGPT` is found by "nano gpt".
    static func addressWords(_ key: String) -> String {
        let shown = key.replacingOccurrences(of: #"^[a-z]+://"#, with: "", options: .regularExpression)
        let plain = shown.removingPercentEncoding ?? shown
        let camel = plain.replacingOccurrences(of: #"([a-z0-9])([A-Z])"#, with: "$1 $2", options: .regularExpression)
        return String((camel == plain ? plain : plain + " " + camel).prefix(600))
    }

    func setTitle(_ title: String, page: Int64) throws {
        try db.run("UPDATE pages SET title = ?, linked = 0, embedded = 0 WHERE id = ?", title, page)
        try db.run("UPDATE documents SET title = ? WHERE page = ?", title, page)
    }

    /// Whether `title` is worth putting in place of `known`. A PDF's tab goes by its file and a loading page by its address,
    /// each time it opens: neither takes the place of a name.
    static func improves(_ title: String, on known: String, address: String) -> Bool {
        func isOnlyAnAddress(_ text: String) -> Bool {
            !text.contains(" ") && (text.lowercased().hasSuffix(".pdf") || text.contains(".") && address.localizedCaseInsensitiveContains(text) || text.contains("://"))
        }
        return !title.isEmpty && title != known && (known.isEmpty || !isOnlyAnAddress(title) || isOnlyAnAddress(known))
    }

    /// The title a page set after its visit was recorded.
    public func retitle(address raw: String, title: String) throws {
        guard !rules.keepsOut(text: title), let address = PageAddress(raw), let known = try db.first("SELECT id, title FROM pages WHERE key = ?", address.key),
              Self.improves(title, on: known.text("title"), address: raw) else { return }
        try db.transaction { try setTitle(title, page: known.int("id")) }
    }

    /// Time a visit was in front, and how far down it was read (0 to 1).
    public func spent(_ seconds: Double, depth: Double, on visit: Int64) throws {
        guard seconds > 0 || depth > 0 else { return }
        try db.transaction {
            guard try db.run("UPDATE visits SET seconds = seconds + ?, depth = max(depth, ?) WHERE id = ?", seconds, depth, visit) > 0 else { return }
            try db.run("UPDATE pages SET seconds = seconds + ?, depth = max(depth, ?) WHERE id = (SELECT page FROM visits WHERE id = ?)", seconds, depth, visit)
        }
    }

    // MARK: What pages said

    public static let longestBody = 400_000
    static let versionsKept = 20

    /// Saves what a page said. A page that changed keeps what it said before. Returns whether anything was new.
    @discardableResult
    public func save(_ reading: PageReading, address raw: String, at: Date) throws -> Bool {
        guard rules.remembering(raw) == .everything, !rules.keepsOut(text: reading.title), let address = PageAddress(raw),
              let known = try db.first("SELECT id, title, text_hash, words, read_at FROM pages WHERE key = ?", address.key) else { return false }
        let page = known.int("id")
        let body = String(reading.text.prefix(Self.longestBody))
        let hash = SHA256.hash(data: Data(body.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        guard hash != known.text("text_hash") else {
            try db.run("UPDATE pages SET read_at = ? WHERE id = ?", at, page)
            return false
        }
        let words = body.split(whereSeparator: { $0.isWhitespace }).count
        try db.transaction {
            let before = try db.first("SELECT body FROM documents WHERE page = ?", page)?.text("body") ?? ""
            if !before.isEmpty, Self.isRevision(before, body) { try keepVersion(before, page: page, words: Int(known.int("words")), at: known.date("read_at") ?? at) }
            try db.run("""
                UPDATE pages SET about = CASE WHEN ?1 <> '' THEN ?1 ELSE about END, author = CASE WHEN ?2 <> '' THEN ?2 ELSE author END,
                    image = CASE WHEN ?3 <> '' THEN ?3 ELSE image END, language = CASE WHEN ?4 <> '' THEN ?4 ELSE language END,
                    published = coalesce(?5, published), title = CASE WHEN title = '' THEN ?6 ELSE title END,
                    words = ?7, text_hash = ?8, read_at = ?9, tags = ?10, linked = 0, embedded = 0, digested = 0 WHERE id = ?11
                """, reading.about, reading.author, reading.image, reading.language, reading.published, reading.title, words, hash, at,
                reading.tags.map { $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n"), page)
            try db.run("""
                UPDATE documents SET body = ?, title = CASE WHEN title = '' THEN ? ELSE title END WHERE page = ?
                """, body, reading.title, page)
            try refreshAbout(page)
            try db.run("DELETE FROM links WHERE page = ?", page)
            for link in reading.links.prefix(400) {
                guard let target = PageAddress(link.address), target.key != address.key, rules.remembering(link.address) != .never else { continue }
                try db.run("INSERT OR IGNORE INTO links(page, key, anchor) VALUES (?,?,?)", page, target.key, String(link.anchor.prefix(200)))
            }
        }
        return true
    }

    /// The words that say what a page is about: its own description, its tags, its author, and what a model made of it.
    func refreshAbout(_ page: Int64) throws {
        try db.run("""
            UPDATE documents SET about = (SELECT trim(about || ' ' || summary || ' ' || replace(tags, char(10), ', ') || ' ' || author) FROM pages WHERE id = ?1)
            WHERE page = ?1
            """, page)
    }

    /// Whether the new text is another edition, not the same page with a counter moved or more of it scrolled in.
    static func isRevision(_ old: String, _ new: String) -> Bool {
        guard old.count > 200 else { return false }
        if new.hasPrefix(old.prefix(old.count * 9 / 10)) { return false }
        func shingles(_ text: String) -> Set<Substring> { Set(text.split(whereSeparator: \.isNewline).filter { $0.count > 40 }) }
        let a = shingles(old), b = shingles(new)
        guard !a.isEmpty else { return abs(old.count - new.count) * 10 > old.count }
        return Double(a.subtracting(b).count) > Double(a.count) * 0.1
    }

    private func keepVersion(_ body: String, page: Int64, words: Int, at: Date) throws {
        guard let packed = try? (Data(body.utf8) as NSData).compressed(using: .lzfse) as Data else { return }
        try db.run("INSERT INTO versions(page, at, words, body) VALUES (?,?,?,?)", page, at, words, packed)
        try db.run("DELETE FROM versions WHERE page = ?1 AND id NOT IN (SELECT id FROM versions WHERE page = ?1 ORDER BY at DESC LIMIT ?2)", page, Self.versionsKept)
    }

    // MARK: Notes

    @discardableResult
    public func addNote(_ text: String, kind: NoteRecord.Kind, address raw: String?, title: String = "", lead: String = "", at: Date) throws -> Int64? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return try db.transaction {
            var page: Int64?
            if let raw, let address = PageAddress(raw) {
                // Saving something from a page is asking to remember it, but a page kept out stays out.
                guard rules.remembering(raw) != .never else { return nil }
                page = try upsertPage(address, raw: raw, title: title, at: at, space: "", folder: "", source: "browsed")
            }
            try db.run("INSERT INTO notes(page, kind, text, lead, at) VALUES (?,?,?,?,?)", page, kind.rawValue, String(text.prefix(20_000)), String(lead.suffix(200)), at)
            let id = db.lastInsertID
            if let page { try refreshNotes(page) }
            return id
        }
    }

    public func deleteNote(_ id: Int64) throws {
        try db.transaction {
            let page = try db.first("SELECT page FROM notes WHERE id = ?", id)?.optionalInt("page")
            try db.run("DELETE FROM notes WHERE id = ?", id)
            if let page { try refreshNotes(page) }
        }
    }

    private func refreshNotes(_ page: Int64) throws {
        try db.run("UPDATE documents SET notes = coalesce((SELECT group_concat(text, char(10)) FROM notes WHERE page = ?1), '') WHERE page = ?1", page)
    }

    // MARK: Where reading stopped

    /// The words at which reading of a page stands now, and how far down it they are. Read to its end, it has no such place;
    /// nor has a page whose text isn't kept, such as one with a password field.
    public func stopped(at words: String, depth: Double, address raw: String, when: Date) throws {
        guard allowsText(raw), !words.isEmpty, let key = PageAddress(raw)?.key else { return }
        guard depth < Self.finished else {
            try db.run("DELETE FROM places WHERE page = (SELECT id FROM pages WHERE key = ?)", key)
            return
        }
        try db.run("""
            INSERT INTO places(page, words, depth, at) SELECT id, ?2, ?3, ?4 FROM pages WHERE key = ?1 AND words > 0
            ON CONFLICT(page) DO UPDATE SET words = excluded.words, depth = excluded.depth, at = excluded.at
            """, key, String(words.prefix(200)), depth, when)
    }
    public static let finished = 0.94

    public func star(_ on: Bool, page: Int64) throws { try db.run("UPDATE pages SET starred = ? WHERE id = ?", on, page) }

    // MARK: Forgetting

    /// Removes pages for good, with their visits, text, notes and links. Entities nothing mentions any more go too.
    @discardableResult
    public func forget(pages ids: [Int64]) throws -> Int {
        try db.transaction {
            for id in ids {
                let key = try db.first("SELECT key FROM pages WHERE id = ?", id)?.text("key") ?? ""
                try db.run("DELETE FROM searches WHERE visit IN (SELECT id FROM visits WHERE page = ?)", id)
                try db.run("DELETE FROM links WHERE key = ?", key)
                try db.run("DELETE FROM pages WHERE id = ?", id)
            }
            try dropUnmentioned()
            return ids.count
        }
    }

    @discardableResult
    public func forget(host: String) throws -> Int {
        try forget(pages: db.rows("SELECT id FROM pages WHERE host = ? OR host LIKE ?", host, "%.\(host)").map { $0.int("id") })
    }

    /// What was recorded since `date`: the visits, and the pages first seen since then.
    @discardableResult
    public func forget(since date: Date) throws -> Int {
        try db.transaction {
            let pages = try db.rows("SELECT id FROM pages WHERE first_seen >= ? AND starred = 0", date).map { $0.int("id") }
            try db.run("DELETE FROM searches WHERE at >= ?", date)
            let touched = try db.rows("SELECT DISTINCT page FROM visits WHERE at >= ?", date).map { $0.int("page") }
            try db.run("DELETE FROM visits WHERE at >= ?", date)
            for page in touched {
                try db.run("""
                    UPDATE pages SET visits = (SELECT count(*) FROM visits WHERE page = ?1), seconds = (SELECT coalesce(sum(seconds), 0) FROM visits WHERE page = ?1),
                        last_seen = coalesce((SELECT max(at) FROM visits WHERE page = ?1), first_seen) WHERE id = ?1
                    """, page)
            }
            return try forget(pages: pages)
        }
    }

    /// Applies the rules to what is already there: what they keep out goes, and text they no longer allow is dropped.
    @discardableResult
    public func applyRules() throws -> (forgotten: Int, silenced: Int) {
        try db.transaction {
            var gone: [Int64] = [], quiet: [Int64] = []
            try db.forEach("SELECT p.id, p.address, p.title, p.words FROM pages p") { row in
                let level = rules.remembering(row.text("address"))
                if level == .never || rules.keepsOut(text: row.text("title")) { gone.append(row.int("id")) }
                else if level == .visitsOnly, row.int("words") > 0 { quiet.append(row.int("id")) }
            }
            try forget(pages: gone)
            for page in quiet { try dropText(page) }
            for search in try db.rows("SELECT id, query FROM searches") where rules.keepsOut(text: search.text("query")) {
                try db.run("DELETE FROM searches WHERE id = ?", search.int("id"))
            }
            return (gone.count, quiet.count)
        }
    }

    private func dropText(_ page: Int64) throws {
        try db.run("DELETE FROM versions WHERE page = ?", page)
        try db.run("DELETE FROM passages WHERE page = ?", page)
        try db.run("DELETE FROM links WHERE page = ?", page)
        try db.run("DELETE FROM mentions WHERE page = ?", page)
        try db.run("DELETE FROM facts WHERE page = ?", page)
        try db.run("DELETE FROM places WHERE page = ?", page)
        try db.run("UPDATE pages SET about = '', summary = '', author = '', tags = '', image = '', words = 0, text_hash = '', linked = 0, embedded = 0 WHERE id = ?", page)
        try db.run("UPDATE documents SET body = '', about = '' WHERE page = ?", page)
    }

    private func dropUnmentioned() throws {
        try db.run("DELETE FROM entities WHERE id NOT IN (SELECT entity FROM mentions) AND id NOT IN (SELECT subject FROM facts) AND id NOT IN (SELECT object FROM facts)")
    }

    // MARK: Settings

    public func setting(_ name: String) throws -> String? { try db.first("SELECT value FROM settings WHERE name = ?", name)?.text("value") }
    public func set(_ name: String, _ value: String) throws {
        try db.run("INSERT INTO settings(name, value) VALUES (?,?) ON CONFLICT(name) DO UPDATE SET value = excluded.value", name, value)
    }

    // MARK: Upkeep

    /// Merges the write-ahead log and refreshes the planner's statistics. Cheap; run when the browser is idle.
    public func tidy() throws { try db.script("PRAGMA optimize; PRAGMA wal_checkpoint(PASSIVE);") }

    /// A whole copy of the database at `url`, made while it is in use.
    public func copy(to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        try db.run("VACUUM INTO ?", url.path)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
