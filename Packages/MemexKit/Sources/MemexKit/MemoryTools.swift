import Foundation

/// What a model may do with the graph: look things up. Used by the assistant and by `memex mcp`; none of it writes.
public struct MemoryTools: Sendable {
    let reader: MemexReader
    public init(_ reader: MemexReader) { self.reader = reader }

    public struct Tool: Sendable {
        public let name: String
        public let about: String
        /// JSON schema of the input, as JSON.
        public let schema: String
        public var schemaObject: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(schema.utf8))) as? [String: Any] ?? [:] }
    }

    public static let all: [Tool] = [
        Tool(name: "search_memory", about: """
            Search every page the user has visited, by words and by meaning. Filters may be written in the query: site:arxiv.org, kind:paper \
            (page, code, paper, video, document, conversation, social), since:2w, before:2026-01-01, about:"name", is:starred, is:noted. \
            Returns pages with an id such as p123, when they were seen, how long they were read, and the words that matched.
            """, schema: #"{"type":"object","properties":{"query":{"type":"string"},"limit":{"type":"integer","minimum":1,"maximum":30}},"required":["query"],"additionalProperties":false}"#),
        Tool(name: "read_page", about: "Read what a visited page said, as saved when the user read it, with the user's notes on it. Long pages come in parts: pass offset to go on.",
             schema: #"{"type":"object","properties":{"id":{"type":"string","description":"p123, or the page's address"},"offset":{"type":"integer","minimum":0}},"required":["id"],"additionalProperties":false}"#),
        Tool(name: "related_pages", about: "Visited pages that belong with one: linked, read in the same trail, about the same names, or alike in meaning.",
             schema: #"{"type":"object","properties":{"id":{"type":"string","description":"p123, or the page's address"}},"required":["id"],"additionalProperties":false}"#),
        Tool(name: "browsing_day", about: "What the user browsed on one day, as trails: what each started from, the pages in it and the time spent.",
             schema: #"{"type":"object","properties":{"day":{"type":"string","description":"2026-03-14, today or yesterday"}},"required":["day"],"additionalProperties":false}"#),
        Tool(name: "look_up_name", about: "A person, organization, project, paper or topic in the user's reading: how much, on which pages, with what else, and what is known of it.",
             schema: #"{"type":"object","properties":{"name":{"type":"string"}},"required":["name"],"additionalProperties":false}"#),
        Tool(name: "recent_searches", about: "What the user has searched the web for, latest first.",
             schema: #"{"type":"object","properties":{"limit":{"type":"integer","minimum":1,"maximum":100}},"additionalProperties":false}"#),
    ]

    public struct Failure: Error, LocalizedError { public let message: String; public var errorDescription: String? { message } }

    static func day(_ date: Date) -> String { MemexReader.dayName(date) }

    static func line(_ page: PageRecord) -> String {
        var parts = ["last seen \(day(page.lastSeen))"]
        if page.seconds >= 60 { parts.append("read \(Int(page.seconds / 60)) min") }
        if page.visits > 1 { parts.append("\(page.visits) visits") }
        if !page.folder.isEmpty { parts.append("filed under \(page.folder)") }
        return "p\(page.id) | \(page.displayTitle) | \(page.address) | \(parts.joined(separator: ", "))"
    }

    private func find(_ raw: String) async throws -> PageRecord {
        let text = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[] \n"))
        if let id = Int64(text.hasPrefix("p") ? String(text.dropFirst()) : text), let page = try await reader.page(id) { return page }
        if let page = try await reader.page(address: text) { return page }
        throw Failure(message: "No visited page has the id or address \(raw). Search for it first.")
    }

    /// Runs a tool. Its input is checked here: a model's JSON may be cut short or of the wrong shape.
    public func run(_ name: String, input: [String: Any], now: Date = Date()) async throws -> String {
        func text(_ key: String) throws -> String {
            guard let value = input[key] as? String, !value.trimmingCharacters(in: .whitespaces).isEmpty else { throw Failure(message: "\(name) needs \"\(key)\", a string.") }
            return value
        }
        func number(_ key: String, _ standard: Int, _ range: ClosedRange<Int>) -> Int { min(range.upperBound, max(range.lowerBound, input[key] as? Int ?? standard)) }
        switch name {
        case "search_memory":
            let hits = try await reader.search(try text("query"), limit: number("limit", 12, 1...30), now: now)
            guard !hits.isEmpty else { return "Nothing the user visited matches." }
            return hits.map { hit in
                let words = hit.snippet.replacingOccurrences(of: SearchHit.open, with: "").replacingOccurrences(of: SearchHit.close, with: "")
                return Self.line(hit.page) + (words.isEmpty ? "" : "\n  \(words)")
            }.joined(separator: "\n")
        case "read_page":
            let page = try await find(try text("id"))
            let body = try await reader.text(page.id)
            let offset = number("offset", 0, 0...10_000_000), length = 24_000
            var out = Self.line(page) + "\n"
            if !page.author.isEmpty { out += "By \(page.author)\n" }
            if offset == 0 {
                if !page.about.isEmpty { out += "\(page.about)\n" }
                let notes = try await reader.notes(page: page.id)
                if !notes.isEmpty { out += "The user's notes:\n" + notes.map { "- \($0.text)" }.joined(separator: "\n") + "\n" }
            }
            guard !body.isEmpty else { return out + "\nThe page's text wasn't saved: it was visited but not read here, or its site is kept to visits only." }
            let part = body.dropFirst(offset).prefix(length)
            out += "\n" + part
            if offset + part.count < body.count { out += "\n\n[Goes on: offset \(offset + part.count) of \(body.count)]" }
            return out
        case "related_pages":
            let page = try await find(try text("id"))
            let related = try await reader.related(to: page.id, limit: 12)
            return related.isEmpty ? "Nothing visited belongs clearly with it." : related.map { "\(Self.line($0.page)) | \($0.reason)" }.joined(separator: "\n")
        case "browsing_day":
            let raw = try text("day")
            guard let date = SearchQuery.date(raw, now: now, calendar: .current) else { throw Failure(message: "\(raw) isn't a day. Write it as 2026-03-14.") }
            return Self.describe(try await reader.day(date))
        case "look_up_name":
            let wanted = try text("name")
            let found = try await reader.entities(matching: wanted, limit: 6)
            guard let entity = found.first(where: { EntityMention.key($0.name) == EntityMention.key(wanted) }) ?? found.first else { return "\(wanted) isn't named on any page the user visited." }
            var out = "\(entity.name) (\(entity.kind.rawValue)), on \(entity.pages) pages\n"
            let facts = try await reader.facts(entity: entity.id, limit: 20)
            if !facts.isEmpty { out += facts.map { "- \($0.subject) \($0.relation) \($0.object) [p\($0.page)]" }.joined(separator: "\n") + "\n" }
            let beside = try await reader.companions(entity: entity.id, limit: 10)
            if !beside.isEmpty { out += "Often with: \(beside.map(\.name).joined(separator: ", "))\n" }
            out += try await reader.pages(entity: entity.id, limit: 15).map(Self.line).joined(separator: "\n")
            if found.count > 1 { out += "\nOther names like it: \(found.filter { $0.id != entity.id }.map(\.name).joined(separator: ", "))" }
            return out
        case "recent_searches":
            let searches = try await reader.recentSearches(limit: number("limit", 40, 1...100))
            return searches.isEmpty ? "No searches yet." : searches.map { "\(Self.day($0.at)) | \($0.engine) | \($0.query)" }.joined(separator: "\n")
        default: throw Failure(message: "There is no tool named \(name).")
        }
    }

    /// A day in words, for a model or a terminal; `saying` adds what the pages looked at longest said.
    public static func describe(_ day: DaySummary, saying: Bool = false) -> String {
        guard day.visits > 0 else { return "Nothing was browsed on \(self.day(day.day))." }
        var out = "\(self.day(day.day)): \(day.pages) pages, \(Int(day.seconds / 60)) minutes\n"
        if !day.topics.isEmpty { out += "Mostly about: \(day.topics.prefix(8).map(\.name).joined(separator: ", "))\n" }
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        let longest = saying ? Set(day.trails.flatMap(\.steps).filter { $0.seconds >= 20 }.sorted { $0.seconds > $1.seconds }.prefix(14).map(\.page.id)) : []
        // The same words on two pages are the site's own, not the page's.
        let abouts = Dictionary(day.trails.flatMap(\.steps).map { ($0.page.about, Set([$0.page.id])) }, uniquingKeysWith: { $0.union($1) })
        for trail in day.trails.reversed() {
            out += "\n\(clock.string(from: trail.start)) \(trail.title) (\(Int(trail.seconds / 60)) min)\n"
            if !trail.searches.isEmpty { out += "  searched: \(trail.searches.prefix(6).joined(separator: "; "))\n" }
            for step in trail.steps.filter({ !$0.page.kind.isPassing }).prefix(15) {
                out += String(repeating: "  ", count: step.depth + 1) + "- [p\(step.page.id)] \(step.page.displayTitle) (\(step.page.host), \(Int(step.seconds)) s)\n"
                let gist = !step.page.summary.isEmpty ? step.page.summary : abouts[step.page.about]?.count == 1 ? step.page.about : ""
                if longest.contains(step.page.id), !gist.isEmpty {
                    out += String(repeating: "  ", count: step.depth + 2) + "says: \(gist.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(260))\n"
                }
            }
        }
        return out
    }
}
