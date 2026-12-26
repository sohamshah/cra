import Foundation

/// How Blas sorts Today. One group name for each title gave broad groups: pages on fonts, model evaluation and Swift all went
/// into "Programming", and a page called "Overview" said nothing. So the model reads a line on what a page is about, where
/// the memory has one, and says what each tab is about before it names a group. Each large group is looked at once more,
/// because a large group is often several. More tabs than fit in one question are sorted in parts, and groups of different
/// parts that mean the same become one. A few tabs of the groups Today has are sorted along, and a tab that lands beside
/// them joins their group. A row that shares nothing with another stays where it is.
///
/// Upstream's way stays for a copy without Blas's look, which upstream's checks run on.
extension TidyTabs {
    /// What the model says of a tab.
    public struct Sorted: Equatable, Sendable {
        public var tab: Int
        public var subject: String
        public var group: String
        public init(tab: Int, subject: String, group: String) { (self.tab, self.subject, self.group) = (tab, subject, group) }
    }

    /// Tabs in one question: its answer has to fit in the model's 4,096 tokens too.
    static let batchSize = 24
    /// A group of this many tabs is looked at again, or of five in a part. From four, good groups came apart as well.
    static let splitsFrom = 6
    /// How near two groups of different parts have to be to become one, and what the model's word that two tabs belong
    /// together adds to that. Both were chosen on five sets of 36 to 55 tabs; values beside them did as well.
    static let nearness: Float = 0.25, trust: Float = 0.3
    /// A part of the tabs that got no answer is asked about again in halves, down to this many.
    static let smallestBatch = 6
    static let maximumAboutLength = 100
    /// Names for what fits nowhere.
    static let catchAlls: Set<String> = ["general", "other", "others", "misc", "miscellaneous", "various", "unknown", "uncategorized", "none"]

    public static let describingInstructions = """
    You sort a person's open browser tabs into groups, like tidying loose papers into labelled folders. Go through the tabs in order. \
    For each one, say first what exactly it is about, then give it a group name. Tabs about the same specific topic, task, trip or \
    project get exactly the same group name, even when they come from different websites. A whole field such as "Programming", \
    "Technology" or "Science" is too broad for a group: name the part of it the tabs share. A tab that shares nothing with the others \
    gets a short name of its own. Name groups by topic, not by website.

    For example, if these were my tabs:
    0: nitehawk cinema - Google Search
    1: Amazon: Amazing Deals on Home Goods, Gifts and More
    2: toaster reviews wirecutter
    3: What you should look for in buying a toaster
    4: June 25 | Weekly View
    5: Barbie Movie | Pavilion Theater
    6: Borrow checker errors explained
    7: Learn Python in a weekend
    8: The Rust Programming Language
    You would answer:
    {"assignments":[{"tab":0,"subject":"Nitehawk cinema showtimes","group":"Movies"},\
    {"tab":1,"subject":"Amazon home goods","group":"Toaster Shopping"},{"tab":2,"subject":"toaster reviews","group":"Toaster Shopping"},\
    {"tab":3,"subject":"choosing a toaster","group":"Toaster Shopping"},{"tab":4,"subject":"weekly calendar","group":"Calendar"},\
    {"tab":5,"subject":"Barbie movie showtimes","group":"Movies"},{"tab":6,"subject":"Rust borrow checker","group":"Rust"},\
    {"tab":7,"subject":"Python tutorial","group":"Python"},{"tab":8,"subject":"Rust language book","group":"Rust"}]}
    """

    public static let splittingInstructions = """
    You check a folder of browser tabs that may hold more than one topic. Give every tab a group name of one to three words. Tabs about \
    the same specific topic, tool, trip or project get exactly the same name. Tabs about different things get different names, even when \
    they are in the same field: a database and a font editor are both software, and belong in different groups. If all the tabs are \
    about one topic, give them all the same name.

    For example, for the folder "Technology" with these tabs:
    0: Rust borrow checker
    1: sourdough hydration calculator
    2: Rust language book
    3: async Rust
    4: baking temperatures
    You would answer:
    {"assignments":[{"tab":0,"group":"Rust"},{"tab":1,"group":"Baking"},{"tab":2,"group":"Rust"},{"tab":3,"group":"Rust"},{"tab":4,"group":"Baking"}]}
    """

    /// Equal parts, none over `batchSize`: a last question about two tabs would find nothing they share with the rest.
    static func batches(_ count: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let parts = (count + batchSize - 1) / batchSize
        return (0..<parts).map { $0 * count / parts ..< ($0 + 1) * count / parts }
    }

    /// The tabs of a question, numbered from 0, each with what it is about.
    static func describingPrompt(_ tabs: ArraySlice<Tab>) -> String {
        "Here are my tabs, in the format 'id: title':\n" + tabs.enumerated().map { place, tab in
            "\(place): \(tab.title)" + (tab.about.isEmpty ? "" : " | \(clip(tab.about, maximumAboutLength))")
        }.joined(separator: "\n")
    }

    static func splittingPrompt(_ name: String, subjects: [String]) -> String {
        "The folder \(String(reflecting: clip(name, maximumNameLength))) has these tabs:\n"
            + subjects.enumerated().map { "\($0.offset): \(clip($0.element, maximumTitleLength))" }.joined(separator: "\n")
    }

    /// A split view's row as one title: each pane's, once.
    public static func title(panes: [String]) -> String {
        var titles: [String] = []
        for title in panes where !title.isEmpty && !titles.contains(title) { titles.append(title) }
        return titles.count < 2 ? titles.first ?? "" : titles.map { clip($0, maximumTitleLength / titles.count) }.joined(separator: " / ")
    }

    /// Asks about the request's tabs. `describe` and `name` put one question to the model, for that many tabs. `meanings` gives
    /// each tab's texts as one direction (BlasKit's Embedder), nil for words it doesn't know. `ends` says which errors end the
    /// run; after any other, that part is asked about in halves, because one page that the model refuses would leave all of
    /// them unsorted. Throws when no part got an answer.
    @MainActor
    public static func sorted(_ request: Request, describe: @MainActor (_ prompt: String, _ tabs: Int) async throws -> [Sorted],
                              name: @MainActor (_ instructions: String, _ prompt: String, _ tabs: Int) async throws -> [(tab: Int, group: String)],
                              meanings: @MainActor (_ texts: [[String]]) async -> [[Float]?],
                              ends: (any Error) -> Bool) async throws -> [Proposal] {
        let tabs = request.tabs + request.members.map(\.tab), parts = batches(tabs.count)
        var said: [Int: Sorted] = [:], problem: (any Error)?
        var waiting = parts
        while !waiting.isEmpty {
            let part = waiting.removeFirst()
            do {
                for answer in try await describe(describingPrompt(tabs[part]), part.count) where part.contains(part.lowerBound + answer.tab) {
                    let tab = part.lowerBound + answer.tab
                    if said[tab] == nil { said[tab] = answer }
                }
            } catch {
                if ends(error) { throw error }
                problem = error
                let half = part.lowerBound + part.count / 2
                if part.count > smallestBatch { waiting.insert(contentsOf: [part.lowerBound..<half, half..<part.upperBound], at: 0) }
            }
        }
        if said.isEmpty, let problem { throw problem }
        var groups = said.mapValues(\.group)

        func ask(_ instructions: String, _ asked: [Int], _ prompt: String) async throws {
            do {
                for answer in try await name(instructions, prompt, asked.count) where asked.indices.contains(answer.tab) && !key(answer.group).isEmpty {
                    groups[asked[answer.tab]] = answer.group
                }
            } catch where !ends(error) { return }
        }
        // Until the parts are joined, a name counts only within its own.
        let part = Dictionary(uniqueKeysWithValues: parts.enumerated().flatMap { number, tabs in tabs.map { ($0, number) } })
        func together() -> [[Int]] {
            Dictionary(grouping: groups.keys, by: { [String(part[$0]!), key(groups[$0]!)] }).values.map { $0.sorted() }.sorted { $0[0] < $1[0] }
        }
        for asked in together() where asked.count >= (parts.count > 1 ? 5 : splitsFrom) {
            try await ask(splittingInstructions, asked, splittingPrompt(groups[asked[0]]!, subjects: asked.map { said[$0]!.subject }))
        }
        if parts.count > 1 {
            let places = groups.keys.sorted(), pieces = together()
            let vectors = await meanings(places.map { [tabs[$0].title, tabs[$0].about, said[$0]!.subject] })
            if vectors.count == places.count, vectors.contains(where: { $0 != nil }) {
                let piece = Dictionary(uniqueKeysWithValues: pieces.enumerated().flatMap { number, tabs in tabs.map { ($0, number) } })
                var taken = Set<String>()
                for cluster in clusters(vectors, together: { piece[places[$0]] == piece[places[$1]] }).map({ $0.map { places[$0] } }) {
                    let name = clusterName(cluster.map { (groups[$0]!, said[$0]!.subject) }, taken: taken)
                    taken.insert(key(name))
                    for place in cluster { groups[place] = name }
                }
            }
        }

        // The group most of the known tabs under a name are from is what the name means.
        var known: [String: String] = [:]
        for (name, places) in Dictionary(grouping: groups.keys.filter { $0 >= request.tabs.count }, by: { key(groups[$0]!) }) {
            let counts = Dictionary(grouping: places, by: { request.members[$0 - request.tabs.count].group }).mapValues(\.count)
            let most = counts.values.max() ?? 0, leading = counts.filter { $0.value == most }
            if leading.count == 1, let group = request.existingGroups.first(where: { $0.id == leading.first?.key }) { known[name] = group.name }
        }
        return groups.filter { $0.key < request.tabs.count && !catchAlls.contains(key($0.value)) }.sorted { $0.key < $1.key }
            .map { Proposal(name: known[key($0.value)] ?? $0.value, tabs: [$0.key]) }
    }
}

// MARK: Joining the parts

extension TidyTabs {
    /// Puts together what is near, the nearest first, by the mean over all pairs. `vectors` are directions; what all of them
    /// share is mostly taken away first, because it tells nothing apart.
    static func clusters(_ vectors: [[Float]?], together: (Int, Int) -> Bool) -> [[Int]] {
        func unit(_ v: [Float]) -> [Float] {
            let length = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
            return length > 1e-6 ? v.map { $0 / length } : v
        }
        var units = vectors.map { $0.map(unit) }
        let known = units.compactMap { $0 }
        if known.count > 2, let size = known.first?.count {
            var mean = [Float](repeating: 0, count: size)
            for v in known where v.count == size { for i in mean.indices { mean[i] += v[i] / Float(known.count) } }
            units = units.map { $0.map { v in unit(zip(v, mean).map { $0 - 0.8 * $1 }) } }
        }
        var near = units.indices.map { a in
            units.indices.map { b -> Float in
                guard let x = units[a], let y = units[b] else { return together(a, b) ? trust : 0 }
                return zip(x, y).reduce(0) { $0 + $1.0 * $1.1 } + (together(a, b) ? trust : 0)
            }
        }
        var found = units.indices.map { [$0] }, left = Array(units.indices)
        while left.count > 1 {
            var best = (near: -Float.infinity, a: 0, b: 0)
            for (place, a) in left.enumerated() { for b in left[(place + 1)...] where near[a][b] > best.near { best = (near[a][b], a, b) } }
            guard best.near >= nearness else { break }
            let (a, b) = (best.a, best.b), (m, n) = (Float(found[a].count), Float(found[b].count))
            for other in left { near[a][other] = (near[a][other] * m + near[b][other] * n) / (m + n); near[other][a] = near[a][other] }
            found[a] += found[b]
            left.removeAll { $0 == b }
        }
        return left.map { found[$0].sorted() }
    }

    /// The name most of a cluster's tabs came with. Another cluster may have it, as two halves of "Programming" do: then what
    /// one of the tabs is about.
    static func clusterName(_ tabs: [(group: String, subject: String)], taken: Set<String>) -> String {
        let counts = Dictionary(grouping: tabs, by: { key($0.group) }).mapValues(\.count)
        let ranked = tabs.enumerated().sorted { (counts[key($0.element.group)]!, $1.offset) > (counts[key($1.element.group)]!, $0.offset) }.map(\.element)
        let names = ranked.map(\.group) + ranked.map(\.subject)
        return names.first { !key($0).isEmpty && !taken.contains(key($0)) } ?? "\(ranked[0].group) \(taken.count + 1)"
    }
}

extension TidyTabs.Request {
    /// A tab that is in one of Today's groups already.
    public struct Member: Equatable, Sendable {
        public var group: UUID
        public var tab: TidyTabs.Tab
        public init(group: UUID, tab: TidyTabs.Tab) { (self.group, self.tab) = (group, tab) }
    }
    /// Known tabs in a question, and of one group.
    public static let maximumMembers = 16, membersOfAGroup = 2

    /// The same request with what each tab is about.
    public func describing(_ about: (UUID) -> String?) -> Self {
        func described(_ tab: TidyTabs.Tab) -> TidyTabs.Tab {
            var tab = tab
            tab.title = TidyTabs.clip(TidyTabs.bounded(tab.title.isEmpty ? tab.host : tab.title, bytes: 160), TidyTabs.maximumTitleLength)
            tab.about = TidyTabs.bounded(about(tab.id) ?? "", bytes: 600)
            return tab
        }
        var request = self
        request.describesTabs = true
        request.tabs = tabs.map(described)
        request.members = members.prefix(Self.maximumMembers).map { .init(group: $0.group, tab: described($0.tab)) }
        return request
    }
}

extension TidyTabs.Plan {
    /// Without the new groups of one tab: a name over a single row is one more row to read.
    var withoutSingles: Self { Self(newGroups: newGroups.filter { $0.tabs.count > 1 }, joins: joins) }
}
