import Foundation

/// A stretch of browsing about one thing: a question, the pages it led to, and where they led.
public struct Trail: Identifiable, Sendable, Equatable {
    public struct Step: Identifiable, Sendable, Equatable {
        public let page: PageRecord
        public let at: Date
        public let seconds: Double
        /// How deep in the trail: 0 where it starts, one more for each link followed.
        public let depth: Int
        public var id: Int64 { page.id }
    }
    public let id: Int64
    public var title: String
    public var steps: [Step]
    public var searches: [String]
    public var topics: [String]
    public var start: Date { steps.map(\.at).min() ?? .distantPast }
    public var end: Date { steps.map { $0.at.addingTimeInterval($0.seconds) }.max() ?? .distantPast }
    public var seconds: Double { steps.reduce(0) { $0 + $1.seconds } }
}

public struct DaySummary: Sendable, Equatable {
    public var day: Date
    public var trails: [Trail]
    public var pages: Int
    public var visits: Int
    public var seconds: Double
    public var topics: [Entity]
    public var hosts: [(host: String, seconds: Double, pages: Int)]
    public var hours: [Double]

    public static func == (a: Self, b: Self) -> Bool { a.day == b.day && a.trails == b.trails && a.visits == b.visits && a.seconds == b.seconds }
}

enum TrailBuilder {
    struct Visit {
        let id: Int64, page: Int64, at: Date, seconds: Double, arrival: Arrival, from: Int64?
        var search: String?
        var entities: Set<Int64> = []
    }

    /// Longest pause within one trail when no link joins the two sides.
    static let pause: TimeInterval = 20 * 60

    /// Groups visits: one that came from another is with it; one typed is with the last trail when it is soon after and
    /// about the same thing.
    static func group(_ visits: [Visit]) -> [[Visit]] {
        var groups: [[Visit]] = [], place: [Int64: Int] = [:]
        for visit in visits.sorted(by: { $0.at < $1.at }) {
            var target = visit.from.flatMap { place[$0] }
            if target == nil {
                target = groups.indices.reversed().first { index in
                    guard let last = groups[index].map({ $0.at.addingTimeInterval($0.seconds) }).max(), visit.at.timeIntervalSince(last) < pause else { return false }
                    let known = groups[index].reduce(into: Set<Int64>()) { $0.formUnion($1.entities) }
                    return groups[index].contains { $0.page == visit.page } || !known.isDisjoint(with: visit.entities)
                }
            }
            if let target { groups[target].append(visit); place[visit.id] = target }
            else { groups.append([visit]); place[visit.id] = groups.count - 1 }
        }
        return groups
    }
}

extension MemexReader {
    /// The trails between two moments, the latest first. Single glances are left out unless `all`.
    public func trails(from start: Date, to end: Date, all: Bool = false) throws -> [Trail] {
        var visits = try db.rows("""
            SELECT v.id, v.page, v.at, v.seconds, v.arrival, v.from_visit, s.query FROM visits v LEFT JOIN searches s ON s.visit = v.id
            WHERE v.at >= ? AND v.at < ? AND v.arrival <> 'imported' ORDER BY v.at
            """, start, end).map { row in
            TrailBuilder.Visit(id: row.int("id"), page: row.int("page"), at: row.date("at") ?? start, seconds: row.double("seconds"),
                               arrival: Arrival(rawValue: row.text("arrival")) ?? .link, from: row.optionalInt("from_visit"), search: row.optionalText("query"))
        }
        guard !visits.isEmpty else { return [] }
        var entities: [Int64: [(id: Int64, name: String, weight: Double, kind: EntityKind)]] = [:]
        for row in try db.rows("""
            SELECT m.page, e.id, e.name, e.kind, m.weight, (SELECT count(*) FROM mentions x WHERE x.entity = e.id) AS n FROM mentions m JOIN entities e ON e.id = m.entity
            WHERE e.hidden = 0 AND m.weight >= 0.4 AND m.page IN (SELECT DISTINCT page FROM visits WHERE at >= ? AND at < ?)
            """, start, end) where row.int("n") < 400 {
            entities[row.int("page"), default: []].append((row.int("id"), row.text("name"), row.double("weight"), EntityKind(rawValue: row.text("kind")) ?? .topic))
        }
        for i in visits.indices { visits[i].entities = Set((entities[visits[i].page] ?? []).filter { $0.kind != .place }.map(\.id)) }
        let records = Dictionary(uniqueKeysWithValues: try pages(Array(Set(visits.map(\.page)))).map { ($0.id, $0) })

        var trails: [Trail] = []
        for group in TrailBuilder.group(visits) {
            var depth: [Int64: Int] = [:], steps: [Trail.Step] = [], place: [Int64: Int] = [:]
            for visit in group {
                let level = visit.from.flatMap { depth[$0] }.map { visit.arrival == .back ? max(0, $0 - 1) : $0 + 1 } ?? 0
                depth[visit.id] = level
                guard let page = records[visit.page] else { continue }
                if let known = place[visit.page] {
                    let step = steps[known]
                    steps[known] = .init(page: page, at: step.at, seconds: step.seconds + visit.seconds, depth: min(step.depth, level))
                } else {
                    place[visit.page] = steps.count
                    steps.append(.init(page: page, at: visit.at, seconds: visit.seconds, depth: min(level, 6)))
                }
            }
            guard let first = group.first, !steps.isEmpty else { continue }
            let seconds = steps.reduce(0) { $0 + $1.seconds }
            if !all, steps.count == 1, seconds < 20 { continue }
            var searches: [String] = []
            for query in group.compactMap(\.search) where !searches.contains(where: { $0.caseInsensitiveCompare(query) == .orderedSame }) { searches.append(query) }
            var weights: [String: Double] = [:]
            for step in steps { for entity in entities[step.page.id] ?? [] { weights[entity.name, default: 0] += entity.weight * (1 + min(step.seconds, 300) / 60) } }
            let topics = weights.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(5).map(\.key)
            let longest = steps.filter { !$0.page.kind.isPassing && !$0.page.title.isEmpty }.max { $0.seconds < $1.seconds }
            let title = searches.first ?? (steps.count > 2 ? topics.first : nil) ?? longest?.page.displayTitle ?? steps[0].page.displayTitle
            trails.append(Trail(id: first.id, title: title, steps: steps, searches: searches, topics: topics))
        }
        return trails.sorted { $0.start > $1.start }
    }

    public func day(_ date: Date, calendar: Calendar = .current) throws -> DaySummary {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let trails = try trails(from: start, to: end)
        let totals = try db.first("SELECT count(DISTINCT page) AS pages, count(*) AS visits, coalesce(sum(seconds), 0) AS seconds FROM visits WHERE at >= ? AND at < ? AND arrival <> 'imported'", start, end)
        let topics = try db.rows("""
            SELECT e.id, e.kind, e.name, e.about, count(DISTINCT v.page) AS pages, sum(m.weight * (1 + min(v.seconds, 600) / 60)) AS weight
            FROM visits v JOIN mentions m ON m.page = v.page JOIN entities e ON e.id = m.entity
            WHERE v.at >= ? AND v.at < ? AND v.arrival <> 'imported' AND e.hidden = 0 GROUP BY e.id ORDER BY weight DESC LIMIT 14
            """, start, end).map(Entity.init)
        let hosts = try db.rows("""
            SELECT p.host, sum(v.seconds) AS seconds, count(DISTINCT p.id) AS pages FROM visits v JOIN pages p ON p.id = v.page
            WHERE v.at >= ? AND v.at < ? AND v.arrival <> 'imported' GROUP BY p.host ORDER BY seconds DESC, pages DESC LIMIT 10
            """, start, end).map { (host: $0.text("host"), seconds: $0.double("seconds"), pages: Int($0.int("pages"))) }
        var hours = [Double](repeating: 0, count: 24)
        for row in try db.rows("SELECT at, seconds FROM visits WHERE at >= ? AND at < ? AND arrival <> 'imported'", start, end) {
            if let at = row.date("at") { hours[calendar.component(.hour, from: at)] += row.double("seconds") }
        }
        return DaySummary(day: start, trails: trails, pages: Int(totals?.int("pages") ?? 0), visits: Int(totals?.int("visits") ?? 0),
                          seconds: totals?.double("seconds") ?? 0, topics: topics, hosts: hosts, hours: hours)
    }

    /// Seconds looked at on each of the last `count` days, oldest first.
    public func activity(days count: Int, now: Date = Date(), calendar: Calendar = .current) throws -> [(day: Date, seconds: Double, pages: Int)] {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: 1 - count, to: today) else { return [] }
        var found: [Date: (Double, Set<Int64>)] = [:]
        for row in try db.rows("SELECT at, seconds, page FROM visits WHERE at >= ? AND arrival <> 'imported'", start) {
            guard let at = row.date("at") else { continue }
            let day = calendar.startOfDay(for: at)
            found[day, default: (0, [])].0 += row.double("seconds")
            found[day]?.1.insert(row.int("page"))
        }
        return (0..<count).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { ($0, found[$0]?.0 ?? 0, found[$0]?.1.count ?? 0) }
        }
    }

    /// The names whose share of what was read lately is most above their share before.
    public func rising(days: Int = 14, now: Date = Date(), limit: Int = 12) throws -> [Entity] {
        let recent = now.addingTimeInterval(-Double(days) * 86400)
        let lately = try entities(since: recent, limit: 200)
        var scored: [(Entity, Double)] = []
        for entity in lately where entity.kind != .place {
            let new = try db.count("SELECT count(DISTINCT v.page) FROM visits v JOIN mentions m ON m.page = v.page WHERE m.entity = ? AND v.at >= ? AND v.arrival <> 'imported'", entity.id, recent)
            guard new >= 2 else { continue }
            let total = try db.count("SELECT count(*) FROM mentions WHERE entity = ?", entity.id)
            scored.append((entity, Double(new) * log2(1 + Double(new) / Double(max(1, total - new) + 1) * 4)))
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }
}
