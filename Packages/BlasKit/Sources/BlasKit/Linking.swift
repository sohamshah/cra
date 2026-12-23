import Foundation

/// The work done on a page after it is recorded: who and what it names, and where it sits among the others. Pages wait
/// in the database, so what a quit interrupts goes on at the next launch.
extension BlasStore {
    public struct Waiting: Sendable {
        public let id: Int64
        public let source: Extraction.Source
        public let folder: String
        /// Its entities are out of date; false when only its vectors are.
        public let link: Bool
    }

    /// Pages waiting for their entities or vectors, the ones read most recently first.
    public func waiting(limit: Int) throws -> [Waiting] {
        try db.rows("""
            SELECT p.id, p.address, p.kind, p.title, p.about, p.summary, p.author, p.tags, p.folder, p.linked, d.body
            FROM pages p JOIN documents d ON d.page = p.id
            WHERE p.linked = 0 OR p.embedded = 0 ORDER BY p.last_seen DESC LIMIT ?
            """, limit).map { row in
            Waiting(id: row.int("id"), source: .init(address: row.text("address"), kind: PageKind(rawValue: row.text("kind")) ?? .page,
                                                            title: row.text("title"), about: row.text("about"), author: row.text("author"),
                                                            tags: row.text("tags").split(separator: "\n").map(String.init), body: row.text("body")),
                           folder: row.text("folder"), link: row.int("linked") == 0)
        }
    }

    public struct Linked: Sendable {
        public let page: Int64
        public let title: String
        public let mentions: [EntityMention]?
        public let passages: [(text: String, vector: Data?)]
    }

    /// What `waiting` needs, worked out off the store so visits are never held up by it.
    public nonisolated static func linked(_ page: Waiting, embedder: Embedder) -> Linked {
        let source = page.source
        let mentions = page.link ? Extraction.mentions(source) : nil
        var texts = [[source.title, source.about, page.folder].filter { !$0.isEmpty }.joined(separator: ". ")]
        if source.kind != .search { texts += Passages.split(source.body) }
        let passages: [(text: String, vector: Data?)] = texts.enumerated().map { place, text in
            guard place == 0 else { return (text, embedder.vector(text).map(Embedder.packed)) }
            // The first stands for the page: what it is about, without its site's name, or every article of an encyclopedia
            // is like every other. With little to go on, the rest of the address says more.
            let address = PageAddress(source.address)
            var read = [PageAddress.subject(of: source.title, host: address?.host ?? ""), source.about, page.folder].joined(separator: ". ")
            if Embedder.telling(read).count < 3, let key = address?.key, let path = key.range(of: address?.host ?? "") { read += " " + BlasStore.addressWords(String(key[path.upperBound...])) }
            return (text, embedder.vector(read).map(Embedder.packed))
        }
        return Linked(page: page.id, title: source.title, mentions: mentions, passages: passages)
    }

    public func save(_ results: [Linked]) throws {
        try db.transaction {
            // Never one that was used before, or a reader couldn't tell what is new (BlasReader.refreshIndex).
            var last = max(try db.first("SELECT max(id) AS last FROM passages")?.int("last") ?? 0, Int64(try setting("lastPassage") ?? "") ?? 0)
            let before = last
            defer { if last != before { try? set("lastPassage", String(last)) } }
            for result in results {
                // Retitled or read again meanwhile: it still waits.
                guard let now = try db.first("SELECT title FROM pages WHERE id = ?", result.page), now.text("title") == result.title else { continue }
                if let mentions = result.mentions {
                    try db.run("DELETE FROM mentions WHERE page = ? AND how IN ('address', 'metadata', 'words')", result.page)
                    for mention in mentions { try add(mention, to: result.page) }
                }
                try db.run("DELETE FROM passages WHERE page = ?", result.page)
                for (place, passage) in result.passages.enumerated() where !passage.text.isEmpty {
                    last += 1
                    try db.run("INSERT INTO passages(id, page, place, text, vector) VALUES (?,?,?,?,?)", last, result.page, place, passage.text, passage.vector)
                }
                try db.run("UPDATE pages SET linked = 1, embedded = 1 WHERE id = ?", result.page)
            }
        }
    }

    func add(_ mention: EntityMention, to page: Int64) throws {
        let entity = try entityID(mention)
        try db.run("""
            INSERT INTO mentions(page, entity, weight, how) VALUES (?,?,?,?)
            ON CONFLICT(page, entity) DO UPDATE SET weight = max(weight, excluded.weight), how = CASE WHEN excluded.weight > weight THEN excluded.how ELSE how END
            """, page, entity, mention.weight, mention.how)
    }

    /// Kinds a reading of words can mistake for each other. One name is one of them, whichever page is asked.
    private static let loose: Set<EntityKind> = [.topic, .person, .organization, .place, .product]

    func entityID(_ mention: EntityMention) throws -> Int64 {
        let key = mention.key
        if mention.identity == nil, Self.loose.contains(mention.kind),
           let known = try db.first("SELECT id, kind FROM entities WHERE key = ? AND kind IN ('topic', 'person', 'organization', 'place', 'product') LIMIT 1", key) {
            // A page's own metadata, or a model that read it, knows better than the tagger.
            if mention.how != "words", known.text("kind") != mention.kind.rawValue {
                try db.run("UPDATE entities SET kind = ? WHERE id = ?", mention.kind.rawValue, known.int("id"))
            }
            return known.int("id")
        }
        if let known = try db.first("SELECT id, name FROM entities WHERE kind = ? AND key = ?", mention.kind.rawValue, key) {
            // A paper first seen by its number gets its title once a page tells it.
            if known.text("name").hasPrefix("arXiv:"), !mention.name.hasPrefix("arXiv:") {
                try db.run("UPDATE entities SET name = ? WHERE id = ?", mention.name, known.int("id"))
            }
            return known.int("id")
        }
        try db.run("INSERT INTO entities(kind, key, name) VALUES (?,?,?)", mention.kind.rawValue, key, mention.name)
        return db.lastInsertID
    }

    /// One turn: links up to `batch` pages and returns how many. 0 when none wait.
    public nonisolated func linkSome(batch: Int = 24, embedder: Embedder) async throws -> Int {
        let pages = try await waiting(limit: batch)
        guard !pages.isEmpty else { return 0 }
        let results = pages.map { Self.linked($0, embedder: embedder) }
        try await save(results)
        return pages.count
    }

    /// Marks every page for new vectors when the embedder isn't the one that made them.
    public func checkEmbedder() throws {
        let version = String(Embedder.version)
        guard try setting("embedder") != version else { return }
        try db.run("UPDATE pages SET embedded = 0")
        try set("embedder", version)
    }

    // MARK: A model's reading

    public struct Digest: Sendable, Equatable {
        public var summary: String
        public var mentions: [EntityMention]
        public var facts: [(subject: String, relation: String, object: String)]
        public init(summary: String, mentions: [EntityMention], facts: [(subject: String, relation: String, object: String)] = []) {
            (self.summary, self.mentions, self.facts) = (summary, mentions, facts)
        }
        public static func == (a: Self, b: Self) -> Bool {
            a.summary == b.summary && a.mentions == b.mentions && a.facts.map { [$0.subject, $0.relation, $0.object] } == b.facts.map { [$0.subject, $0.relation, $0.object] }
        }
    }

    /// Pages worth a model's time: really read (or starred, or noted), with text it hasn't read yet.
    public func waitingForDigest(limit: Int, atLeast seconds: Double = 25) throws -> [(page: PageRecord, body: String)] {
        try db.rows("""
            SELECT \(PageRecord.columns), d.body FROM pages p JOIN documents d ON d.page = p.id
            WHERE p.digested = 0 AND p.words > 80 AND p.kind NOT IN ('search', 'mail', 'home')
                AND (p.seconds >= ? OR p.starred = 1 OR d.notes <> '') ORDER BY p.last_seen DESC LIMIT ?
            """, seconds, limit).map { (PageRecord($0), $0.text("body")) }
    }

    public func save(_ digest: Digest, page: Int64) throws {
        try db.transaction {
            try db.run("UPDATE pages SET summary = ?, digested = 1 WHERE id = ?", digest.summary, page)
            try refreshAbout(page)
            try db.run("DELETE FROM mentions WHERE page = ? AND how = 'model'", page)
            try db.run("DELETE FROM facts WHERE page = ?", page)
            for mention in digest.mentions { try add(mention, to: page) }
            for fact in digest.facts {
                guard let subject = try anyEntity(named: fact.subject), let object = try anyEntity(named: fact.object), subject != object else { continue }
                try db.run("INSERT OR IGNORE INTO facts(page, subject, relation, object, at) VALUES (?,?,?,?,?)", page, subject, fact.relation, object, Date())
            }
        }
    }

    public func skipDigest(page: Int64) throws { try db.run("UPDATE pages SET digested = 2 WHERE id = ?", page) }

    private func anyEntity(named name: String) throws -> Int64? {
        let key = EntityMention.key(name)
        guard !key.isEmpty else { return nil }
        return try db.first("SELECT id FROM entities WHERE key = ? ORDER BY (SELECT count(*) FROM mentions WHERE entity = entities.id) DESC LIMIT 1", key)?.int("id")
    }

    public func hide(entity: Int64) throws { try db.run("UPDATE entities SET hidden = 1 WHERE id = ?", entity) }
}
