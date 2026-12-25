import Foundation

/// A week or a month of reading, as one layer of all of it.
public struct Layer: Identifiable, Sendable, Equatable {
    /// What kind of reading, by what it takes to read it. A search or a home page is a way to something, so it isn't counted.
    public enum Kind: String, CaseIterable, Sendable {
        case pages, papers, code, posts, videos, documents

        public init?(_ kind: PageKind) {
            switch kind {
            case .page: self = .pages
            case .paper, .pdf: self = .papers
            case .code: self = .code
            case .social, .conversation, .mail: self = .posts
            case .video: self = .videos
            case .document, .artifact, .file: self = .documents
            case .search, .home: return nil
            }
        }
    }
    public struct Bed: Sendable, Equatable {
        public let kind: Kind
        public let pages: Int
    }

    public let start: Date, end: Date
    /// Pages first seen in it, or visited in it.
    public let pages: Int
    /// Those of them never seen before it: over all layers, each page once.
    public let new: Int
    /// Those pages by kind, the kind read latest in it on top.
    public let beds: [Bed]
    /// How often its pages were visited, on average: 1 for pages nobody came back to.
    public let returns: Double
    /// Highlights and notes made in it, and its starred pages.
    public let saved: Int
    /// The names that set it apart from the others, the most telling first.
    public let names: [Entity]
    /// Whole weeks or months without a page between it and the one before it.
    public let gap: Int
    public var id: Date { start }
}

public enum LayerSpan: String, CaseIterable, Sendable {
    case week, month
    var component: Calendar.Component { self == .week ? .weekOfYear : .month }
}

/// What is in one layer.
public struct LayerContents: Sendable {
    public var names: [Entity] = []
    public var pages: [PageRecord] = []
    public var searches: [String] = []
    public var notes: [(note: NoteRecord, page: PageRecord?)] = []
    public var hosts: [(host: String, pages: Int)] = []
}

extension BlasReader {
    /// Everything read, a layer a week or a month, the newest first. The whole memory is read for it: on 46,000 pages with
    /// 65,000 names it takes about a tenth of a second, so a view asks when it opens, not at every change.
    public func layers(by span: LayerSpan, names perLayer: Int = 5, calendar: Calendar = .current) throws -> [Layer] {
        struct Name { var weight = 0.0, pages = 0, host = "", isWide = false }
        struct Made { var pages: Set<Int64> = [], times: [Layer.Kind: (count: Int, sum: Double)] = [:], visits = 0, saved = 0, new = 0, names: [Int64: Name] = [:] }
        var made: [Date: Made] = [:], kinds: [Int64: Layer.Kind] = [:], firstIn: [Int64: (layer: Date, host: String)] = [:]
        // One week or month is asked for once, not for each of its pages.
        var known: DateInterval?
        func layer(of date: Date) -> Date {
            if let known, date >= known.start, date < known.end { return known.start }
            let found = calendar.dateInterval(of: span.component, for: date) ?? DateInterval(start: date, duration: 1)
            known = found
            return found.start
        }
        func add(_ page: Int64, _ kind: Layer.Kind, at: Date, visits: Int) {
            let start = layer(of: at)
            guard made[start, default: Made()].pages.insert(page).inserted else { return }
            made[start]!.visits += visits
            let known = made[start]!.times[kind] ?? (0, 0)
            made[start]!.times[kind] = (known.count + 1, known.sum + at.timeIntervalSince(start))
        }
        try db.forEach("SELECT id, kind, host, first_seen, visits, starred FROM pages ORDER BY first_seen") { row in
            guard let kind = PageKind(rawValue: row.text("kind")).flatMap(Layer.Kind.init), let at = row.date("first_seen") else { return }
            let id = row.int("id")
            kinds[id] = kind
            add(id, kind, at: at, visits: max(1, Int(row.int("visits"))))
            firstIn[id] = (layer(of: at), row.text("host"))
            made[layer(of: at)]!.new += 1
            if row.int("starred") != 0 { made[layer(of: at)]!.saved += 1 }
        }
        // Come back to later: it is in that layer too.
        try db.forEach("SELECT page, at FROM visits WHERE arrival <> 'imported' ORDER BY at") { row in
            if let kind = kinds[row.int("page")], let at = row.date("at") { add(row.int("page"), kind, at: at, visits: 1) }
        }
        try db.forEach("SELECT at FROM notes ORDER BY at") { row in
            if let at = row.date("at") { made[layer(of: at), default: Made()].saved += 1 }
        }

        var spread: [Int64: Int] = [:], kindOf: [Int64: EntityKind] = [:]
        try db.forEach("SELECT m.page, m.entity, m.weight, e.kind FROM mentions m JOIN entities e ON e.id = m.entity WHERE e.hidden = 0 AND e.kind <> 'place' AND m.weight >= 0.4") { row in
            let entity = row.int("entity")
            spread[entity, default: 0] += 1
            guard let seen = firstIn[row.int("page")] else { return }
            if kindOf[entity] == nil { kindOf[entity] = EntityKind(rawValue: row.text("kind")) ?? .topic }
            made[seen.layer]!.names[entity, default: Name(host: seen.host)].weight += row.double("weight")
            made[seen.layer]!.names[entity]!.pages += 1
            if made[seen.layer]!.names[entity]!.host != seen.host { made[seen.layer]!.names[entity]!.isWide = true }
        }
        let all = Double(max(2, kinds.count))
        var telling: [Date: [Int64]] = [:]
        for (start, layer) in made {
            // On two pages of it at least, once it has pages enough, and more often in it than elsewhere.
            let least = layer.pages.count >= 12 ? 2 : 1, share = Double(layer.pages.count) / all
            telling[start] = layer.names.filter { $0.value.pages >= least && spread[$0.key]! < 400 }
                .map { id, name -> (id: Int64, score: Double) in
                    // Ten times as often as elsewhere is as good as only here: a subject read all year counts beside a hotel seen once.
                    let lift = min(10, Double(name.pages) / (Double(spread[id]!) * share)), kind = kindOf[id] ?? .topic
                    // One site's word for something says less than several sites', except for what lives on one. A company is seldom the subject.
                    let trust = (name.isWide || kind == .project || kind == .paper ? 1 : 0.45) * (kind == .organization ? 0.6 : 1)
                    return (id, name.weight * log(1 + lift) * trust)
                }
                .sorted { ($0.score, $1.id) > ($1.score, $0.id) }.prefix(perLayer * 3).map(\.id)
        }
        let wanted = Set(telling.values.joined())
        var names: [Int64: String] = [:]
        if !wanted.isEmpty { try db.forEach("SELECT id, name FROM entities") { row in if wanted.contains(row.int("id")) { names[row.int("id")] = row.text("name") } } }

        var layers: [Layer] = [], before: Date?
        for start in made.keys.sorted() {
            let layer = made[start]!
            guard !layer.pages.isEmpty else { continue }
            let end = calendar.date(byAdding: span.component, value: 1, to: start) ?? start
            let between = before.flatMap { calendar.dateComponents([span.component], from: $0, to: start).value(for: span.component) } ?? 0
            before = end
            layers.append(Layer(start: start, end: end, pages: layer.pages.count, new: layer.new,
                                beds: layer.times.sorted { ($0.value.sum / Double($0.value.count), $1.key.rawValue) > ($1.value.sum / Double($1.value.count), $0.key.rawValue) }.map { .init(kind: $0.key, pages: $0.value.count) },
                                returns: Double(layer.visits) / Double(layer.pages.count), saved: layer.saved,
                                names: Self.told(telling[start]!.compactMap { id in names[id].map { Entity(id: id, kind: kindOf[id] ?? .topic, name: $0, pages: layer.names[id]!.pages) } }, most: perLayer), gap: max(0, between)))
        }
        return layers.reversed()
    }

    /// A subject under its fullest name only: "Bell" and "founding" say nothing beside "Bell founding". A shorter name
    /// on more than twice the pages is a subject of its own, and it stays.
    static func told(_ names: [Entity], most: Int) -> [Entity] {
        let words = names.map { " " + $0.name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") + " " }
        return Array(names.indices.filter { short in
            !names.indices.contains { full in words[full].count > words[short].count && words[full].contains(words[short]) && names[full].pages * 2 >= names[short].pages }
        }.prefix(most).map { names[$0] })
    }

    /// What was read between two moments.
    public func contents(from start: Date, to end: Date, limit: Int = 6) throws -> LayerContents {
        var found = LayerContents()
        // Seen first then, or visited then.
        let within = "p.id IN (SELECT id FROM pages WHERE first_seen >= ?1 AND first_seen < ?2 UNION SELECT page FROM visits WHERE at >= ?1 AND at < ?2 AND arrival <> 'imported') AND p.kind NOT IN ('search', 'home')"
        found.pages = try db.rows("""
            SELECT \(PageRecord.columns) FROM pages p WHERE \(within) AND p.title <> ''
            ORDER BY p.starred DESC, min(p.seconds, 900) / 60.0 + min(p.visits, 12) DESC, p.words > 0 DESC, p.last_seen DESC LIMIT ?3
            """, start, end, limit * 3).map(PageRecord.init)
        // One article at several addresses is listed once.
        var titles: Set<String> = []
        found.pages = Array(found.pages.filter { titles.insert($0.title.lowercased()).inserted }.prefix(limit))
        found.hosts = try db.rows("SELECT p.host, count(*) AS n FROM pages p WHERE \(within) GROUP BY p.host ORDER BY n DESC, p.host LIMIT ?3", start, end, limit).map { ($0.text("host"), Int($0.int("n"))) }
        found.searches = try db.rows("SELECT query, max(at) AS at FROM searches WHERE at >= ? AND at < ? GROUP BY lower(query) ORDER BY at DESC LIMIT ?", start, end, limit * 2).map { $0.text("query") }
        found.notes = try db.rows("SELECT * FROM notes WHERE at >= ? AND at < ? ORDER BY at DESC LIMIT ?", start, end, limit).map { row in
            let note = NoteRecord(row)
            return (note, try note.page.flatMap { try page($0) })
        }
        return found
    }

    /// Pages that name something, by the month they were first seen in: from the first such month to this one, the oldest first.
    public func growth(entity: Int64, now: Date = Date(), calendar: Calendar = .current) throws -> [(month: Date, pages: Int)] {
        var counts: [Date: Int] = [:]
        for row in try db.rows("SELECT p.first_seen FROM mentions m JOIN pages p ON p.id = m.page WHERE m.entity = ?", entity) {
            if let at = row.date("first_seen"), let month = calendar.dateInterval(of: .month, for: at)?.start { counts[month, default: 0] += 1 }
        }
        guard var month = counts.keys.min(), let last = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        var months: [(Date, Int)] = []
        while month <= last, months.count < 600 {
            months.append((month, counts[month] ?? 0))
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return months
    }
}
