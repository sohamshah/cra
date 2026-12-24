import Foundation

public struct GraphNode: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case entity(EntityKind), page(PageKind) }
    /// Entities keep their id; a page's is negative.
    public let id: Int64
    public let kind: Kind
    public let name: String
    public let weight: Double
    public var pageID: Int64? { id < 0 ? -id : nil }
}

public struct GraphEdge: Hashable, Sendable {
    public let a: Int64
    public let b: Int64
    public let weight: Double
    /// What a model read the two to be to each other, if it did.
    public let relation: String?
    /// Two pages, `b` opened from `a`: a step of a trail, where the rest say only that the two belong together.
    public let isTrail: Bool
    public init(a: Int64, b: Int64, weight: Double, relation: String?, isTrail: Bool = false) {
        (self.a, self.b, self.weight, self.relation, self.isTrail) = (a, b, weight, relation, isTrail)
    }
}

public struct GraphData: Sendable, Equatable {
    public var nodes: [GraphNode] = []
    public var edges: [GraphEdge] = []
    public init(nodes: [GraphNode] = [], edges: [GraphEdge] = []) { (self.nodes, self.edges) = (nodes, edges) }
}

extension BlasReader {
    /// The names read about most, joined where they are on the same pages more than chance would have them.
    public func overview(since: Date? = nil, limit: Int = 90) throws -> GraphData {
        let entities = try self.entities(since: since, limit: limit * 2).filter { $0.pages > 1 }.prefix(limit)
        guard !entities.isEmpty else { return GraphData() }
        // Pages by the names on them, then the names two by two: a join of the table with itself takes ten times as long.
        let place = Dictionary(uniqueKeysWithValues: entities.enumerated().map { ($1.id, $0) }), count = entities.count
        var named: [Int64: [Int]] = [:], together = [Int](repeating: 0, count: count * count)
        for (i, entity) in entities.enumerated() {
            try db.forEach("SELECT page FROM mentions WHERE entity = ?", with: [entity.id]) { named[$0.int("page"), default: []].append(i) }
        }
        for on in named.values where on.count > 1 { for a in on { for b in on where b > a { together[a * count + b] += 1 } } }
        var edges: [GraphEdge] = []
        let list = Array(entities)
        for a in 0..<count { for b in a + 1..<max(a + 1, count) where together[a * count + b] > 1 {
            let (one, two) = list[a].id < list[b].id ? (list[a], list[b]) : (list[b], list[a])
            edges.append(GraphEdge(a: one.id, b: two.id, weight: Double(together[a * count + b]) / (Double(one.pages) * Double(two.pages)).squareRoot(), relation: nil))
        } }
        // Each keeps its strongest few, or a busy name ties everything into a ball.
        var kept: Set<GraphEdge> = []
        var beside: [[GraphEdge]] = Array(repeating: [], count: count)
        for edge in edges { beside[place[edge.a]!].append(edge); beside[place[edge.b]!].append(edge) }
        for some in beside { kept.formUnion(some.sorted { ($0.weight, $1.a, $1.b) > ($1.weight, $0.a, $0.b) }.prefix(4)) }
        edges = kept.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
        return GraphData(nodes: entities.map { GraphNode(id: $0.id, kind: .entity($0.kind), name: $0.name, weight: $0.weight) }, edges: edges)
    }

    /// Around one name: its pages, and the names beside it on them.
    public func around(entity: Int64, pages pageLimit: Int = 24, names: Int = 24) throws -> GraphData {
        guard let centre = try self.entity(entity) else { return GraphData() }
        let pages = try self.pages(entity: entity, limit: pageLimit)
        let companions = try self.companions(entity: entity, limit: names)
        var nodes = [GraphNode(id: centre.id, kind: .entity(centre.kind), name: centre.name, weight: 40)]
        nodes += companions.map { GraphNode(id: $0.id, kind: .entity($0.kind), name: $0.name, weight: $0.weight) }
        nodes += pages.map { GraphNode(id: -$0.id, kind: .page($0.kind), name: $0.displayTitle, weight: 1 + $0.seconds / 60) }
        let shown = Set(nodes.map(\.id))
        var edges: Set<GraphEdge> = []
        for page in pages {
            for mention in try db.rows("SELECT entity, weight FROM mentions WHERE page = ?", page.id) where shown.contains(mention.int("entity")) {
                edges.insert(GraphEdge(a: mention.int("entity"), b: -page.id, weight: mention.double("weight"), relation: nil))
            }
        }
        for row in try db.rows("SELECT subject, object, relation FROM facts WHERE subject = ?1 OR object = ?1 LIMIT 60", entity)
        where shown.contains(row.int("subject")) && shown.contains(row.int("object")) {
            edges.insert(GraphEdge(a: row.int("subject"), b: row.int("object"), weight: 1, relation: row.text("relation")))
        }
        for companion in companions where !edges.contains(where: { $0.a == companion.id || $0.b == companion.id }) {
            edges.insert(GraphEdge(a: centre.id, b: companion.id, weight: 0.5, relation: nil))
        }
        for page in pages {
            for row in try db.rows("SELECT DISTINCT later.page AS next FROM visits later JOIN visits earlier ON later.from_visit = earlier.id WHERE earlier.page = ?1 AND later.page != ?1", page.id)
            where shown.contains(-row.int("next")) {
                edges.insert(GraphEdge(a: -page.id, b: -row.int("next"), weight: 0.3, relation: nil, isTrail: true))
            }
        }
        return GraphData(nodes: nodes, edges: edges.sorted { ($0.a, $0.b) < ($1.a, $1.b) })
    }
}

/// Places a graph's nodes: joined ones pull together, all push apart. The same graph always settles the same way.
public struct GraphLayout: Sendable {
    public struct Point: Sendable, Equatable { public var x: Double, y: Double
        public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }
    }
    public private(set) var points: [Point]
    private var speed: [Point]
    private let springs: [(a: Int, b: Int, weight: Double)]
    public let radii: [Double]
    public private(set) var heat = 1.0
    /// Held where the pointer has it.
    public var held: Int?

    public init(_ graph: GraphData, keeping old: [Int64: Point] = [:]) {
        let index = Dictionary(uniqueKeysWithValues: graph.nodes.enumerated().map { ($1.id, $0) })
        let golden = Double.pi * (3 - 5.0.squareRoot())
        points = graph.nodes.enumerated().map { i, node in
            old[node.id] ?? Point(x: 26 * Double(i + 1).squareRoot() * cos(Double(i) * golden), y: 26 * Double(i + 1).squareRoot() * sin(Double(i) * golden))
        }
        speed = Array(repeating: Point(x: 0, y: 0), count: graph.nodes.count)
        springs = graph.edges.compactMap { edge in index[edge.a].flatMap { a in index[edge.b].map { (a, $0, min(1, max(0.1, edge.weight))) } } }
        let heaviest = graph.nodes.map(\.weight).max() ?? 1
        // The least still holds a sign that says what kind of thing it is.
        radii = graph.nodes.map { 10 + 9 * (max(0, $0.weight) / max(heaviest, 0.001)).squareRoot() }
    }

    public var bounds: CGRect? {
        guard let first = points.first else { return nil }
        let (left, right) = points.reduce((first.x, first.x)) { (min($0.0, $1.x), max($0.1, $1.x)) }
        let (top, bottom) = points.reduce((first.y, first.y)) { (min($0.0, $1.y), max($0.1, $1.y)) }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public var isSettled: Bool { heat < 0.02 && held == nil }
    public mutating func warm(_ to: Double = 0.4) { heat = max(heat, to) }
    public mutating func move(_ index: Int, to point: Point) { points[index] = point; speed[index] = Point(x: 0, y: 0) }

    public mutating func step() {
        let n = points.count
        guard n > 1 else { heat = 0; return }
        var force = [Point](repeating: Point(x: 0, y: 0), count: n)
        for i in 0..<n {
            for j in (i + 1)..<n {
                var dx = points[i].x - points[j].x, dy = points[i].y - points[j].y
                if dx == 0, dy == 0 { dx = Double(i - j) * 0.01; dy = 0.01 }
                let square = max(dx * dx + dy * dy, 25)
                let distance = square.squareRoot()
                var push = 2600 / square
                let room = radii[i] + radii[j] + 10
                if distance < room { push += (room - distance) * 0.25 }
                force[i].x += dx / distance * push; force[i].y += dy / distance * push
                force[j].x -= dx / distance * push; force[j].y -= dy / distance * push
            }
            force[i].x -= points[i].x * 0.012
            force[i].y -= points[i].y * 0.012
        }
        for spring in springs {
            let dx = points[spring.b].x - points[spring.a].x, dy = points[spring.b].y - points[spring.a].y
            let distance = max((dx * dx + dy * dy).squareRoot(), 0.1)
            let pull = (distance - 70 - radii[spring.a] - radii[spring.b]) * 0.05 * (0.4 + spring.weight)
            force[spring.a].x += dx / distance * pull; force[spring.a].y += dy / distance * pull
            force[spring.b].x -= dx / distance * pull; force[spring.b].y -= dy / distance * pull
        }
        for i in 0..<n where i != held {
            speed[i].x = (speed[i].x + force[i].x * heat) * 0.6
            speed[i].y = (speed[i].y + force[i].y * heat) * 0.6
            let fast = (speed[i].x * speed[i].x + speed[i].y * speed[i].y).squareRoot()
            if fast > 30 { speed[i].x *= 30 / fast; speed[i].y *= 30 / fast }
            points[i].x += speed[i].x
            points[i].y += speed[i].y
        }
        heat *= 0.985
    }

    public mutating func settle(_ steps: Int = 300) { for _ in 0..<steps where !isSettled { step() } }
}
