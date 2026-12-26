import Foundation

public struct SearchHit: Identifiable, Sendable, Equatable {
    public var page: PageRecord
    public var score: Double
    /// The words around the match, the matched ones between `SearchHit.open` and `SearchHit.close`.
    public var snippet: String
    /// Found by what it means, without the words.
    public var byMeaning: Bool
    public var id: Int64 { page.id }

    public static let open = "\u{2}", close = "\u{3}"
}

/// Everything that is only read: search, related pages, days, the graph. A connection of its own, so a long search never
/// holds up a visit being written, and the `blas` command can read while the browser runs.
public actor BlasReader {
    public nonisolated let path: String
    let db: SQLite
    public let embedder: Embedder
    private var index = VectorIndex()
    /// What the index was made from: the database's version, how many passages there were and the last one's id.
    private var indexed: (version: Int, count: Int, last: Int64) = (-1, 0, 0)
    private var passagesOf: [Int64: Int] = [:]
    private var indexUsed = Date.distantPast

    public init(path: String, embedder: Embedder = Embedder()) throws {
        self.path = path
        self.embedder = embedder
        db = try SQLite(path: path, readOnly: true)
    }

    public func close() { db.close() }
    /// Statements run so far: a view nobody sees should add none.
    public var statementsRun: Int { db.ran }

    // MARK: Pages

    public func page(_ id: Int64) throws -> PageRecord? { try db.first("SELECT \(PageRecord.columns) FROM pages p WHERE p.id = ?", id).map(PageRecord.init) }
    public func page(address: String) throws -> PageRecord? {
        guard let key = PageAddress(address)?.key else { return nil }
        return try db.first("SELECT \(PageRecord.columns) FROM pages p WHERE p.key = ?", key).map(PageRecord.init)
    }
    public func pages(_ ids: [Int64]) throws -> [PageRecord] {
        var found: [Int64: PageRecord] = [:]
        for start in stride(from: 0, to: ids.count, by: 400) {
            let some = Array(ids[start..<min(start + 400, ids.count)])
            let marks = Array(repeating: "?", count: some.count).joined(separator: ",")
            for row in try db.rows("SELECT \(PageRecord.columns) FROM pages p WHERE p.id IN (\(marks))", with: some) { found[row.int("id")] = PageRecord(row) }
        }
        return ids.compactMap { found[$0] }
    }

    /// What each address's page is about: its own description, or what a model made of it, or how it begins. Nothing for a page
    /// that only other profiles have opened.
    public func abouts(_ addresses: [String], profile: String) throws -> [String: String] {
        var found: [String: String] = [:]
        for address in Set(addresses) {
            guard let key = PageAddress(address)?.key, let row = try db.first("""
                SELECT p.title, p.about, p.summary, substr(d.body, 1, 400) AS body FROM pages p LEFT JOIN documents d ON d.page = p.id
                WHERE p.key = ? AND (EXISTS(SELECT 1 FROM visits v WHERE v.page = p.id AND v.profile = ?) OR NOT EXISTS(SELECT 1 FROM visits v WHERE v.page = p.id))
                """, key, profile) else { continue }
            let title = row.text("title")
            for text in ["about", "summary", "body"] {
                var line = row.text(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if !title.isEmpty, line.hasPrefix(title) { line = String(line.dropFirst(title.count)).trimmingCharacters(in: .whitespaces) }
                if line.count > 12 { found[address] = line; break }
            }
        }
        return found
    }

    public func text(_ page: Int64) throws -> String { try db.first("SELECT body FROM documents WHERE page = ?", page)?.text("body") ?? "" }

    public struct Version: Identifiable, Sendable { public let id: Int64; public let at: Date; public let words: Int }
    public func versions(_ page: Int64) throws -> [Version] {
        try db.rows("SELECT id, at, words FROM versions WHERE page = ? ORDER BY at DESC", page).map { Version(id: $0.int("id"), at: $0.date("at") ?? .distantPast, words: Int($0.int("words"))) }
    }
    public func text(version: Int64) throws -> String {
        guard let data = try db.first("SELECT body FROM versions WHERE id = ?", version)?.data("body"),
              let plain = try? (data as NSData).decompressed(using: .lzfse) as Data else { return "" }
        return String(decoding: plain, as: UTF8.self)
    }

    /// The page a visit was to.
    public func page(visit: Int64) throws -> PageRecord? {
        try db.first("SELECT \(PageRecord.columns) FROM pages p JOIN visits v ON v.page = p.id WHERE v.id = ?", visit).map(PageRecord.init)
    }
    public func visits(page: Int64, limit: Int = 100) throws -> [VisitRecord] {
        try db.rows("SELECT * FROM visits WHERE page = ? ORDER BY at DESC LIMIT ?", page, limit).map(VisitRecord.init)
    }

    /// The pages this one was come to from, and went on to, most travelled first.
    public func neighbours(_ page: Int64, limit: Int = 8) throws -> (from: [PageRecord], to: [PageRecord]) {
        let from = try db.rows("""
            SELECT \(PageRecord.columns), count(*) AS n FROM visits v JOIN visits b ON b.id = v.from_visit JOIN pages p ON p.id = b.page
            WHERE v.page = ?1 AND b.page <> ?1 AND v.arrival <> 'back' GROUP BY p.id ORDER BY n DESC, p.last_seen DESC LIMIT ?2
            """, page, limit).map(PageRecord.init)
        let to = try db.rows("""
            SELECT \(PageRecord.columns), count(*) AS n FROM visits b JOIN visits v ON v.from_visit = b.id JOIN pages p ON p.id = v.page
            WHERE b.page = ?1 AND v.page <> ?1 AND v.arrival <> 'back' GROUP BY p.id ORDER BY n DESC, p.last_seen DESC LIMIT ?2
            """, page, limit).map(PageRecord.init)
        return (from, to)
    }

    /// Pages kept here that link to this one, and that this one links to.
    public func linked(_ page: Int64, limit: Int = 12) throws -> (here: [PageRecord], away: [PageRecord]) {
        let here = try db.rows("""
            SELECT \(PageRecord.columns) FROM links l JOIN pages p ON p.id = l.page
            WHERE l.key = (SELECT key FROM pages WHERE id = ?1) AND l.page <> ?1 ORDER BY p.seconds DESC, p.last_seen DESC LIMIT ?2
            """, page, limit).map(PageRecord.init)
        let away = try db.rows("""
            SELECT \(PageRecord.columns) FROM links l JOIN pages p ON p.key = l.key WHERE l.page = ?1 AND p.id <> ?1 AND p.kind <> 'home'
            ORDER BY p.seconds DESC, p.last_seen DESC LIMIT ?2
            """, page, limit).map(PageRecord.init)
        return (here, away)
    }

    public func notes(page: Int64) throws -> [NoteRecord] { try db.rows("SELECT * FROM notes WHERE page = ? ORDER BY at", page).map(NoteRecord.init) }

    /// Where reading of a page stopped, nil when it was read to its end or is too short to have a place.
    public struct Place: Sendable, Equatable { public let words: String; public let depth: Double; public let at: Date }
    public func place(page: Int64) throws -> Place? {
        try db.first("SELECT words, depth, at FROM places WHERE page = ?", page).map { Place(words: $0.text("words"), depth: $0.double("depth"), at: $0.date("at") ?? .distantPast) }
    }

    public func recentNotes(limit: Int = 100) throws -> [(note: NoteRecord, page: PageRecord?)] {
        try db.rows("SELECT * FROM notes ORDER BY at DESC LIMIT ?", limit).map { row in
            let note = NoteRecord(row)
            return (note, try note.page.flatMap { try page($0) })
        }
    }

    // MARK: Search

    /// Gives back the vectors, 300 bytes a passage, when nothing asked for them in the last `seconds`. The next search reads
    /// them again, in well under a tenth of a second.
    public func rest(after seconds: Double, now: Date = Date()) {
        guard index.count > 0, now.timeIntervalSince(indexUsed) > seconds else { return }
        (index, indexed, passagesOf) = (VectorIndex(), (-1, 0, 0), [:])
        embedder.rest()
        db.releaseMemory()
    }
    var isResting: Bool { index.count == 0 }

    /// Brings the vectors up to date. Passages get ever higher ids and are never edited (BlasStore.save), so what is new
    /// comes after the last one read, and a page with new ones has lost its old ones.
    private func refreshIndex() throws {
        indexUsed = Date()
        let version = try db.count("PRAGMA data_version")
        guard version != indexed.version else { return }
        let count = try db.count("SELECT count(*) FROM passages")
        if indexed.last > 0, !index.isStale {
            var added: [(page: Int64, passage: Int64, vector: Data?)] = []
            try db.forEach("SELECT id, page, vector FROM passages WHERE id > ? ORDER BY id", with: [indexed.last]) { added.append(($0.int("page"), $0.int("id"), $0.data("vector"))) }
            let pages = Set(added.map(\.page))
            let replaced = pages.reduce(0) { $0 + (passagesOf[$1] ?? 0) }
            // Otherwise something was forgotten too: read it all again.
            if indexed.count - replaced + added.count == count {
                index.remove(pages: pages)
                for page in pages { passagesOf[page] = 0 }
                for passage in added { passagesOf[passage.page, default: 0] += 1; if let vector = passage.vector { index.append(page: passage.page, passage: passage.passage, vector: vector) } }
                indexed = (version, count, added.last?.passage ?? indexed.last)
                return
            }
        }
        var fresh = VectorIndex(), last: Int64 = 0
        fresh.reserve(count)
        passagesOf = [:]
        index = VectorIndex()
        try db.forEach("SELECT id, page, vector FROM passages ORDER BY id") { row in
            last = row.int("id")
            passagesOf[row.int("page"), default: 0] += 1
            if let vector = row.data("vector") { fresh.append(page: row.int("page"), passage: last, vector: vector) }
        }
        fresh.centre()
        (index, indexed) = (fresh, (version, count, last))
    }

    private func filters(_ query: SearchQuery) -> (sql: String, arguments: [SQLBindable?]) {
        var parts: [String] = [], arguments: [SQLBindable?] = []
        func add(_ sql: String, _ values: SQLBindable?...) { parts.append(sql); arguments += values }
        if let site = query.site { add("(p.host = ? OR p.host LIKE ?)", site, "%.\(site)") }
        if let kind = query.kind { add("p.kind = ?", kind.rawValue) }
        if let space = query.space { add("(p.space LIKE ? OR p.folder LIKE ?)", "\(space)%", "\(space)%") }
        if let since = query.since { add("p.last_seen >= ?", since) }
        if let before = query.before { add("p.first_seen < ?", before) }
        if query.starred { add("p.starred = 1") }
        if query.unread { add("p.seconds < 10 AND p.source <> 'arc'") }
        if query.noted { add("EXISTS(SELECT 1 FROM notes n WHERE n.page = p.id)") }
        if let entity = query.entity {
            add("EXISTS(SELECT 1 FROM mentions m JOIN entities e ON e.id = m.entity WHERE m.page = p.id AND e.key LIKE ?)", "%\(EntityMention.key(entity))%")
        }
        if let profile = query.profile {
            add("(EXISTS(SELECT 1 FROM visits v WHERE v.page = p.id AND v.profile = ?) OR NOT EXISTS(SELECT 1 FROM visits v WHERE v.page = p.id))", profile)
        }
        return (parts.isEmpty ? "1" : parts.joined(separator: " AND "), arguments)
    }

    /// Pages for what was typed: those with its words and those with its meaning, merged by rank, then moved by how much
    /// each was read and how lately. `quick` leaves meaning out (the command bar, at every key).
    public func search(_ raw: String, limit: Int = 40, quick: Bool = false, profile: String? = nil, now: Date = Date()) throws -> [SearchHit] {
        var query = SearchQuery(raw, now: now)
        query.profile = profile
        return try search(query, limit: limit, quick: quick, now: now)
    }

    public func search(_ query: SearchQuery, limit: Int = 40, quick: Bool = false, now: Date = Date()) throws -> [SearchHit] {
        let (filter, arguments) = filters(query), isNarrowed = query.hasFilters || query.profile != nil
        guard query.hasWords else {
            guard query.hasFilters else { return [] }
            return try db.rows("SELECT \(PageRecord.columns) FROM pages p WHERE \(filter) ORDER BY p.last_seen DESC LIMIT ?", with: arguments + [limit])
                .map { SearchHit(page: PageRecord($0), score: 0, snippet: "", byMeaning: false) }
        }
        var ranks: [Int64: Double] = [:], worded: Set<Int64> = []
        let pool = max(limit * 3, 60)
        func take(_ match: String?, weight: Double) throws {
            guard let match else { return }
            let rows = try db.rows("""
                SELECT w.rowid AS id FROM page_words w JOIN pages p ON p.id = w.rowid WHERE page_words MATCH ? AND \(filter)
                ORDER BY bm25(page_words, 8.0, 3.0, 4.0, 1.0, 5.0) LIMIT ?
                """, with: [match] + arguments + [pool])
            for (place, row) in rows.enumerated() where !worded.contains(row.int("id")) {
                ranks[row.int("id"), default: 0] += weight / Double(20 + place)
                worded.insert(row.int("id"))
            }
        }
        try take(query.match(all: true), weight: 1)
        if worded.count < 8, query.words.count + query.phrases.count > 1 { try take(query.match(all: false), weight: 0.35) }

        var passages: [Int64: Int64] = [:]
        if !quick, query.phrases.isEmpty, let vector = embedder.vector(query.text) {
            try refreshIndex()
            let near = index.nearest(vector, limit: isNarrowed ? 2000 : pool, atLeast: 0.3)
            let allowed: Set<Int64>? = isNarrowed ? Set(try db.rows("SELECT p.id FROM pages p WHERE \(filter)", with: arguments).map { $0.int("id") }) : nil
            var place = 0
            for hit in near where allowed?.contains(hit.page) ?? true {
                ranks[hit.page, default: 0] += 0.8 / Double(20 + place) * Double(min(1, max(0.3, hit.score * 1.4)))
                passages[hit.page] = hit.passage
                place += 1
                if place == pool { break }
            }
        }
        guard !ranks.isEmpty else { return [] }

        let unwanted = query.unwanted.map { $0.lowercased() }
        let telling = query.words.map { $0.lowercased() }.filter { !Embedder.common.contains($0) }
        let candidates = ranks.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(pool).map(\.key)
        var hits = try pages(candidates).compactMap { page -> SearchHit? in
            let title = page.title.lowercased()
            if unwanted.contains(where: { title.contains($0) }) { return nil }
            var score = ranks[page.id] ?? 0
            // Read for ten minutes says more than opened once; last week more than three years ago.
            score *= 1 + 0.12 * min(4, log2(1 + page.seconds / 30)) + 0.05 * min(4, log2(1 + Double(page.visits)))
            let days = max(0, now.timeIntervalSince(page.lastSeen) / 86400)
            score *= 0.75 + 0.5 * exp(-days / 60)
            if page.starred { score *= 1.3 }
            if page.kind.isPassing { score *= 0.35 }
            if !telling.isEmpty { score *= 1 + 0.6 * Double(telling.filter(title.contains).count) / Double(telling.count) }
            return SearchHit(page: page, score: score, snippet: "", byMeaning: !worded.contains(page.id))
        }
        hits.sort { $0.score > $1.score }
        // The short link a page was reached through says nothing its page doesn't.
        let titles = Set(hits.filter { !PageAddress.isShortener($0.page.host) }.map(\.page.title))
        hits = Array(hits.filter { !PageAddress.isShortener($0.page.host) || !titles.contains($0.page.title) }.prefix(limit))
        guard !quick else { return hits }
        for i in hits.indices { hits[i].snippet = try snippet(hits[i], query: query, passage: passages[hits[i].id]) }
        return hits
    }

    private func snippet(_ hit: SearchHit, query: SearchQuery, passage: Int64?) throws -> String {
        if !hit.byMeaning, let match = query.match(all: false),
           let row = try db.first("SELECT snippet(page_words, -1, ?, ?, '…', 28) AS s FROM page_words WHERE page_words MATCH ? AND rowid = ?", SearchHit.open, SearchHit.close, match, hit.id) {
            let found = row.text("s").split(whereSeparator: \.isNewline).joined(separator: " ")
            let plain = found.replacingOccurrences(of: SearchHit.open, with: "").replacingOccurrences(of: SearchHit.close, with: "").trimmingCharacters(in: CharacterSet(charactersIn: "… "))
            // The title is over the snippet already.
            if !hit.page.title.contains(plain) { return found }
        }
        if let passage, let text = try db.first("SELECT text FROM passages WHERE id = ?", passage)?.text("text") {
            return String(text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(240))
        }
        return String((hit.page.summary.isEmpty ? hit.page.about : hit.page.summary).prefix(240))
    }

    /// The passages that best answer a question, for a model to read and quote.
    public struct Evidence: Sendable { public let page: PageRecord; public let text: String }
    public func evidence(for question: String, pages count: Int = 10, budget: Int = 24_000, now: Date = Date()) throws -> [Evidence] {
        let hits = try search(question, limit: count, now: now).filter { !$0.page.kind.isPassing }
        guard !hits.isEmpty else { return [] }
        let vector = embedder.vector(SearchQuery(question, now: now).text)
        var found: [Evidence] = [], used = 0
        for hit in hits {
            let rows = try db.rows("SELECT place, text, vector FROM passages WHERE page = ? ORDER BY place", hit.id)
            let telling = SearchQuery(question, now: now).words.map { $0.lowercased() }.filter { !Embedder.common.contains($0) }
            let scored = rows.map { row -> (place: Int64, text: String, score: Double) in
                let text = row.text("text"), low = text.lowercased()
                var score = Double(telling.filter(low.contains).count) / Double(max(1, telling.count))
                if let vector, let packed = row.data("vector"), let other = Embedder.unpacked(packed) {
                    score += Double(zip(vector, other).reduce(Float(0)) { $0 + $1.0 * $1.1 })
                }
                return (row.int("place"), text, score)
            }
            var text = hit.page.summary.isEmpty ? "" : hit.page.summary + "\n"
            text += scored.filter { $0.place > 0 }.sorted { $0.score > $1.score }.prefix(3).sorted { $0.place < $1.place }.map(\.text).joined(separator: "\n…\n")
            if text.isEmpty { text = hit.page.about }
            let room = budget - used
            guard room > 200 else { break }
            text = String(text.prefix(min(room, 3200)))
            used += text.count
            found.append(Evidence(page: hit.page, text: text))
        }
        return found
    }

    // MARK: Related

    public struct Related: Identifiable, Sendable, Equatable {
        public let page: PageRecord
        /// Why, in a few words: "Mentions Yann LeCun", "You came from here", "Similar".
        public let reason: String
        public let score: Double
        public var id: Int64 { page.id }
    }

    /// Pages that belong with this one: linked, travelled between, sharing names that few pages have, or alike in meaning.
    public func related(to page: Int64, limit: Int = 10) throws -> [Related] {
        guard let source = try self.page(page) else { return [] }
        var scores: [Int64: (score: Double, reason: String, best: Double)] = [:]
        func add(_ id: Int64, _ score: Double, _ reason: String) {
            guard id != page else { return }
            let known = scores[id] ?? (0, reason, 0)
            scores[id] = (known.score + score, score > known.best ? reason : known.reason, max(known.best, score))
        }
        let travelled = try neighbours(page)
        for p in travelled.from { add(p.id, 0.5, "You came from here") }
        for p in travelled.to { add(p.id, 0.5, "You went on to this") }
        let links = try linked(page)
        for p in links.here { add(p.id, 0.7, "Links to this page") }
        for p in links.away { add(p.id, 0.45, "Linked from this page") }
        let total = Double(max(2, try db.count("SELECT count(*) FROM pages")))
        for mention in try db.rows("""
            SELECT m.entity, m.weight, e.name, (SELECT count(*) FROM mentions x WHERE x.entity = m.entity) AS pages
            FROM mentions m JOIN entities e ON e.id = m.entity WHERE m.page = ? AND e.hidden = 0
            """, page) {
            let count = mention.double("pages")
            // A name on every page of a site ties nothing together.
            guard count > 1, count < max(12, total * 0.02) else { continue }
            let rarity = log(total / count) / log(total)
            for other in try db.rows("SELECT page, weight FROM mentions WHERE entity = ? AND page <> ? ORDER BY weight DESC LIMIT 60", mention.int("entity"), page) {
                add(other.int("page"), rarity * mention.double("weight") * other.double("weight"), "Also about \(mention.text("name"))")
            }
        }
        // What the page is about: its head and its passages together, the head counting twice.
        let own = try db.rows("SELECT vector FROM passages WHERE page = ? ORDER BY place LIMIT 16", page).compactMap { $0.data("vector").flatMap(Embedder.unpacked) }
        if let head = own.first, own.count > 1 || Embedder.telling(source.title + " " + source.about).count > 1 {
            var sum = head
            for vector in own { for i in sum.indices { sum[i] += vector[i] } }
            try refreshIndex()
            for hit in index.nearest(Embedder.unit(sum) ?? head, limit: 60, excluding: [page], atLeast: 0.5) { add(hit.page, Double(hit.score) * 0.6, "Similar") }
        }
        let best = scores.sorted { ($0.value.score, $1.key) > ($1.value.score, $0.key) }.prefix(limit * 4)
        var titles: Set<String> = [source.title.lowercased()]
        var found: [Related] = []
        for page in try pages(best.map(\.key)) where !page.kind.isPassing && !page.title.isEmpty {
            // One article at five addresses is one article.
            guard titles.insert(page.title.lowercased()).inserted, let known = scores[page.id], known.score >= 0.18 else { continue }
            // One word is like too much.
            if known.reason == "Similar", page.words == 0, Embedder.telling(PageAddress.subject(of: page.title, host: page.host) + " " + page.about).count < 2 { continue }
            found.append(Related(page: page, reason: known.reason, score: known.score))
            if found.count == limit { break }
        }
        return found
    }

    // MARK: Entities

    public func entities(matching text: String = "", kind: EntityKind? = nil, since: Date? = nil, limit: Int = 100) throws -> [Entity] {
        var sql = """
            SELECT e.id, e.kind, e.name, e.about, count(*) AS pages, sum(m.weight * (1 + 0.3 * min(p.seconds, 600) / 60)) AS weight
            FROM entities e JOIN mentions m ON m.entity = e.id JOIN pages p ON p.id = m.page WHERE e.hidden = 0
            """
        var arguments: [SQLBindable?] = []
        if !text.isEmpty { sql += " AND e.key LIKE ?"; arguments.append("%\(EntityMention.key(text))%") }
        if let kind { sql += " AND e.kind = ?"; arguments.append(kind.rawValue) }
        if let since { sql += " AND p.last_seen >= ?"; arguments.append(since) }
        // On many pages of few sites, it is the site's own name or furniture. A project or a paper lives on one site.
        sql += " GROUP BY e.id HAVING e.kind IN ('project', 'paper') OR count(*) < 10 OR count(DISTINCT p.host) * 12 >= count(*)"
        return try db.rows(sql + " ORDER BY weight DESC LIMIT ?", with: arguments + [limit]).map(Entity.init)
    }

    public func entity(_ id: Int64) throws -> Entity? {
        try db.first("SELECT e.*, count(m.page) AS pages, coalesce(sum(m.weight), 0) AS weight FROM entities e LEFT JOIN mentions m ON m.entity = e.id WHERE e.id = ? GROUP BY e.id", id).map(Entity.init)
    }

    public func entities(page: Int64, limit: Int = 16) throws -> [Entity] {
        try db.rows("""
            SELECT e.id, e.kind, e.name, e.about, m.weight, (SELECT count(*) FROM mentions x WHERE x.entity = e.id) AS pages
            FROM mentions m JOIN entities e ON e.id = m.entity WHERE m.page = ? AND e.hidden = 0 ORDER BY m.weight DESC LIMIT ?
            """, page, limit).map(Entity.init)
    }

    public func pages(entity: Int64, limit: Int = 100) throws -> [PageRecord] {
        try db.rows("""
            SELECT \(PageRecord.columns) FROM mentions m JOIN pages p ON p.id = m.page WHERE m.entity = ?
            ORDER BY m.weight * (1 + min(p.seconds, 600) / 120) DESC, p.last_seen DESC LIMIT ?
            """, entity, limit).map(PageRecord.init)
    }

    /// The names most often on the same pages as this one.
    public func companions(entity: Int64, limit: Int = 16) throws -> [Entity] {
        try db.rows("""
            SELECT e.id, e.kind, e.name, e.about, count(*) AS pages, sum(b.weight * a.weight) AS weight
            FROM mentions a JOIN mentions b ON b.page = a.page AND b.entity <> a.entity JOIN entities e ON e.id = b.entity
            WHERE a.entity = ? AND e.hidden = 0 GROUP BY e.id ORDER BY weight DESC LIMIT ?
            """, entity, limit).map(Entity.init)
    }

    public func facts(entity: Int64, limit: Int = 40) throws -> [Fact] {
        try db.rows("""
            SELECT s.name AS subject, f.relation, o.name AS object, f.page FROM facts f JOIN entities s ON s.id = f.subject JOIN entities o ON o.id = f.object
            WHERE f.subject = ?1 OR f.object = ?1 ORDER BY f.at DESC LIMIT ?2
            """, entity, limit).map { Fact(subject: $0.text("subject"), relation: $0.text("relation"), object: $0.text("object"), page: $0.int("page")) }
    }

    // MARK: Lists

    public func recent(limit: Int = 50) throws -> [PageRecord] {
        try db.rows("SELECT \(PageRecord.columns) FROM pages p WHERE p.visits > 0 ORDER BY p.last_seen DESC LIMIT ?", limit).map(PageRecord.init)
    }

    public func recentSearches(limit: Int = 50) throws -> [SearchRecord] {
        try db.rows("SELECT engine, query, max(at) AS at, sum(times) AS times FROM searches GROUP BY lower(query) ORDER BY at DESC LIMIT ?", limit)
            .map { SearchRecord(engine: $0.text("engine"), query: $0.text("query"), at: $0.date("at") ?? .distantPast, times: Int($0.int("times"))) }
    }

    /// Opened from a link or a search and hardly looked at since: what was meant for later.
    public func neverGotTo(since: Date, limit: Int = 60) throws -> [PageRecord] {
        try db.rows("""
            SELECT \(PageRecord.columns) FROM pages p WHERE p.first_seen >= ? AND p.visits > 0 AND p.seconds < 8 AND p.kind NOT IN ('search', 'home', 'mail')
                AND p.title <> '' AND EXISTS(SELECT 1 FROM visits v WHERE v.page = p.id AND v.arrival = 'opened') ORDER BY p.first_seen DESC LIMIT ?
            """, since, limit).map(PageRecord.init)
    }

    /// Read closely once and not since: worth another look. The days apart grow with the times it was read.
    public func revisit(now: Date = Date(), limit: Int = 12) throws -> [PageRecord] {
        let old = now.addingTimeInterval(-14 * 86400)
        let rows = try db.rows("""
            SELECT \(PageRecord.columns) FROM pages p WHERE p.last_seen < ? AND p.kind NOT IN ('search', 'home', 'mail', 'social', 'conversation')
                AND p.title <> '' AND (p.starred = 1 OR p.seconds >= 120 OR EXISTS(SELECT 1 FROM notes n WHERE n.page = p.id) OR (p.source = 'arc' AND p.folder <> ''))
            """, old).map(PageRecord.init)
        // The same ones all day, others tomorrow.
        let day = UInt64(now.timeIntervalSince1970 / 86400)
        func draw(_ page: PageRecord) -> Double {
            var x = UInt64(bitPattern: page.id) &* 0x9E37_79B9_7F4A_7C15 ^ day &* 0xD1B5_4A32_D192_ED03
            x ^= x >> 31; x = x &* 0x94D0_49BB_1331_11EB; x ^= x >> 29
            let worth = 1 + log2(1 + page.seconds / 60) + (page.starred ? 3 : 0)
            return pow(Double(x % 1_000_000 + 1) / 1_000_001, 1 / worth)
        }
        return rows.map { ($0, draw($0)) }.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    /// Seen on this day in other years, for the start page.
    public func onThisDay(now: Date = Date(), calendar: Calendar = .current, limit: Int = 8) throws -> [PageRecord] {
        var found: [PageRecord] = []
        for years in 1...6 {
            guard let day = calendar.date(byAdding: .year, value: -years, to: calendar.startOfDay(for: now)) else { continue }
            found += try db.rows("""
                SELECT \(PageRecord.columns) FROM pages p WHERE p.first_seen >= ? AND p.first_seen < ? AND p.kind NOT IN ('search', 'home', 'mail') AND p.title <> ''
                ORDER BY p.visits DESC LIMIT ?
                """, day, day.addingTimeInterval(86400), limit).map(PageRecord.init)
        }
        return Array(found.prefix(limit))
    }

    public func stats() throws -> BlasStats {
        var stats = BlasStats()
        if let row = try db.first("""
            SELECT count(*) AS pages, sum(words > 0) AS read, sum(words) AS words, sum(seconds) AS seconds, min(first_seen) AS since,
                sum(linked = 0) AS unlinked, sum(embedded = 0) AS unembedded FROM pages
            """) {
            stats.pages = Int(row.int("pages")); stats.read = Int(row.int("read")); stats.words = Int(row.int("words"))
            stats.seconds = row.double("seconds"); stats.since = row.date("since")
            stats.waitingToLink = Int(row.int("unlinked")); stats.waitingToEmbed = Int(row.int("unembedded"))
        }
        stats.visits = try db.count("SELECT count(*) FROM visits")
        stats.entities = try db.count("SELECT count(*) FROM entities")
        stats.mentions = try db.count("SELECT count(*) FROM mentions")
        stats.searches = try db.count("SELECT count(*) FROM searches")
        stats.notes = try db.count("SELECT count(*) FROM notes")
        for suffix in ["", "-wal"] {
            stats.bytes += ((try? FileManager.default.attributesOfItem(atPath: path + suffix)[.size] as? Int) ?? nil) ?? 0
        }
        return stats
    }

    public func setting(_ name: String) throws -> String? { try db.first("SELECT value FROM settings WHERE name = ?", name)?.text("value") }
}
