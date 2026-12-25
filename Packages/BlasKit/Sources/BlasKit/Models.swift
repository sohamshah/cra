import Foundation

public struct PageRecord: Identifiable, Hashable, Sendable, Codable {
    public var id: Int64
    public var key: String
    public var address: String
    public var host: String
    public var kind: PageKind
    public var title: String
    public var about: String
    public var summary: String
    public var author: String
    public var published: Date?
    public var firstSeen: Date
    public var lastSeen: Date
    public var visits: Int
    public var seconds: Double
    public var words: Int
    public var space: String
    public var folder: String
    public var source: String
    public var starred: Bool

    public var displayTitle: String { title.isEmpty ? key.replacingOccurrences(of: "https://", with: "") : title }

    init(_ row: SQLRow) {
        id = row.int("id")
        key = row.text("key")
        address = row.text("address")
        host = row.text("host")
        kind = PageKind(rawValue: row.text("kind")) ?? .page
        title = row.text("title")
        about = row.text("about")
        summary = row.text("summary")
        author = row.text("author")
        published = row.date("published")
        firstSeen = row.date("first_seen") ?? .distantPast
        lastSeen = row.date("last_seen") ?? .distantPast
        visits = Int(row.int("visits"))
        seconds = row.double("seconds")
        words = Int(row.int("words"))
        space = row.text("space")
        folder = row.text("folder")
        source = row.text("source")
        starred = row.int("starred") != 0
    }

    static let columns = """
        p.id, p.key, p.address, p.host, p.kind, p.title, p.about, p.summary, p.author, p.published, p.first_seen, p.last_seen,
        p.visits, p.seconds, p.words, p.space, p.folder, p.source, p.starred
        """
}

/// How a page was come to.
public enum Arrival: String, Codable, Sendable, CaseIterable {
    /// A link on the page before, in the same tab.
    case link
    /// A link that opened a tab of its own.
    case opened
    /// Its address typed or picked in the command bar, or opened from another app.
    case typed
    /// The page changed its own address (an app of one page).
    case within
    /// Back or forward to a page the tab had been on.
    case back
    /// A tab kept from an earlier day, looked at again.
    case returned
    /// Brought in from another browser's history.
    case imported
}

public struct VisitRecord: Identifiable, Hashable, Sendable, Codable {
    public var id: Int64
    public var page: Int64
    public var at: Date
    public var seconds: Double
    public var arrival: Arrival
    public var from: Int64?
    public var space: String

    init(_ row: SQLRow) {
        id = row.int("id")
        page = row.int("page")
        at = row.date("at") ?? .distantPast
        seconds = row.double("seconds")
        arrival = Arrival(rawValue: row.text("arrival")) ?? .link
        from = row.optionalInt("from_visit")
        space = row.text("space")
    }

    public init(id: Int64, page: Int64, at: Date, seconds: Double, arrival: Arrival, from: Int64?, space: String) {
        (self.id, self.page, self.at, self.seconds, self.arrival, self.from, self.space) = (id, page, at, seconds, arrival, from, space)
    }
}

public enum EntityKind: String, Codable, CaseIterable, Sendable {
    case topic, person, organization, place, project, paper, product
}

public struct Entity: Identifiable, Hashable, Sendable, Codable {
    public var id: Int64
    public var kind: EntityKind
    public var name: String
    public var about: String
    /// Pages that mention it.
    public var pages: Int
    public var weight: Double

    init(_ row: SQLRow) {
        id = row.int("id")
        kind = EntityKind(rawValue: row.text("kind")) ?? .topic
        name = row.text("name")
        about = row.text("about")
        pages = Int(row.int("pages"))
        weight = row.double("weight")
    }

    public init(id: Int64, kind: EntityKind, name: String, about: String = "", pages: Int = 0, weight: Double = 0) {
        (self.id, self.kind, self.name, self.about, self.pages, self.weight) = (id, kind, name, about, pages, weight)
    }
}

public struct EntityMention: Hashable, Sendable {
    public var kind: EntityKind
    public var name: String
    public var weight: Double
    /// Where it was read: the address, the page's own metadata, its words, or a model.
    public var how: String
    /// What it is whatever it is called: a paper's arXiv number, a repository's path.
    public var identity: String?

    public init(_ kind: EntityKind, _ name: String, weight: Double, how: String, identity: String? = nil) {
        (self.kind, self.name, self.weight, self.how, self.identity) = (kind, name, weight, how, identity)
    }

    public var key: String { identity ?? Self.key(name) }

    /// The name whatever its case, accents or number: "AI agents" and "AI Agent" are one.
    public static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .split(whereSeparator: { $0.isWhitespace }).map { word in
                word.count > 3 && word.last == "s" && !["ss", "us", "is"].contains(word.suffix(2)) ? word.dropLast() : word
            }.joined(separator: " ")
    }
}

public struct Fact: Hashable, Sendable, Codable {
    public var subject: String
    public var relation: String
    public var object: String
    public var page: Int64
}

public struct NoteRecord: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Codable, Sendable { case highlight, note }
    public var id: Int64
    public var page: Int64?
    public var kind: Kind
    public var text: String
    public var at: Date
    /// Of a highlight, the words before it on its page.
    public var lead: String

    init(_ row: SQLRow) {
        id = row.int("id")
        page = row.optionalInt("page")
        kind = Kind(rawValue: row.text("kind")) ?? .note
        text = row.text("text")
        at = row.date("at") ?? .distantPast
        lead = row.text("lead")
    }
}

public struct SearchRecord: Hashable, Sendable, Codable {
    public var engine: String
    public var query: String
    public var at: Date
    public var times: Int
}

/// What a page said, as read from it.
public struct PageReading: Sendable, Equatable {
    public var title: String
    public var about: String
    public var author: String
    public var siteName: String
    public var image: String
    public var language: String
    public var published: Date?
    public var tags: [String]
    public var text: String
    public var links: [Link]

    public struct Link: Sendable, Hashable {
        public var address: String
        public var anchor: String
        public init(address: String, anchor: String) { (self.address, self.anchor) = (address, anchor) }
    }

    public init(title: String = "", about: String = "", author: String = "", siteName: String = "", image: String = "", language: String = "",
                published: Date? = nil, tags: [String] = [], text: String = "", links: [Link] = []) {
        (self.title, self.about, self.author, self.siteName, self.image) = (title, about, author, siteName, image)
        (self.language, self.published, self.tags, self.text, self.links) = (language, published, tags, text, links)
    }
}

public struct BlasStats: Sendable, Equatable, Codable {
    public var pages = 0, visits = 0, read = 0, entities = 0, mentions = 0, searches = 0, notes = 0
    public var words = 0, seconds = 0.0
    public var waitingToLink = 0, waitingToEmbed = 0
    public var since: Date?
    public var bytes = 0
}
