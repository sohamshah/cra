@testable import CraCore
import Foundation
import Testing

/// How Blas sorts Today (TidyTabs+Topics), with a model that answers as told.
@MainActor
struct TidyTopicsTests {
    struct Refused: Error {}
    struct Gone: Error {}

    private func request(_ titles: [String], existing: [TidyTabs.ExistingGroup] = []) -> TidyTabs.Request {
        TidyTabs.request(tabs: titles.map { .init(id: UUID(), title: $0, host: "") }, existingGroups: existing, maximumBytes: .max)!.describing { _ in nil }
    }

    /// The titles in a question, by their numbers.
    private func titles(_ prompt: String) -> [String] {
        prompt.split(separator: "\n").dropFirst().map { String($0.drop { $0 != " " }.dropFirst()) }
    }

    /// Runs with one group name for each title; the tabs of each new group and of each existing one.
    private func groups(_ request: TidyTabs.Request, group: @escaping (String) -> String, split: @escaping (String) -> String? = { _ in nil },
                        meanings: ([[String]]) -> [[Float]?] = { _ in [] }) async throws -> TidyTabs.Plan {
        request.plan(try await TidyTabs.sorted(request) { prompt, _ in
            titles(prompt).enumerated().map { .init(tab: $0.offset, subject: $0.element, group: group($0.element)) }
        } name: { _, prompt, _ in
            titles(prompt).enumerated().compactMap { tab, title in split(title).map { (tab, $0) } }
        } meanings: { meanings($0) } ends: { $0 is Gone })
    }

    @Test func aQuestionHoldsEqualPartsOfTheTabs() {
        #expect(TidyTabs.batches(0).isEmpty)
        #expect(TidyTabs.batches(24) == [0..<24])
        #expect(TidyTabs.batches(25) == [0..<12, 12..<25])
        #expect(TidyTabs.batches(60) == [0..<20, 20..<40, 40..<60])
    }

    @Test func aTabAloneInItsGroupStaysLoose() async throws {
        let plan = try await groups(request(["Tokio", "Lisbon", "Smol", "Misc a", "Misc b"])) { $0 == "Lisbon" ? "Travel" : $0.hasPrefix("Misc") ? "Other" : "Async Rust" }
        #expect(plan == .init(newGroups: [.init(name: "Async Rust", tabs: [0, 2])], joins: [:]))
    }

    @Test func aLargeGroupIsLookedAtAgain() async throws {
        let mixed = ["rust a", "font a", "rust b", "font b", "rust c", "font c"]
        let plan = try await groups(request(mixed)) { _ in "Programming" } split: { $0.hasPrefix("rust") ? "Rust" : "Fonts" }
        #expect(plan.newGroups == [.init(name: "Rust", tabs: [0, 2, 4]), .init(name: "Fonts", tabs: [1, 3, 5])])
        let five = try await groups(request(Array(mixed.dropLast()))) { _ in "Programming" } split: { $0.hasPrefix("rust") ? "Rust" : "Fonts" }
        #expect(five.newGroups.map(\.name) == ["Programming"])
    }

    @Test func aPageTheModelRefusesLeavesTheOthersSorted() async throws {
        let request = request((0..<12).map { $0 == 9 ? "refused" : "tab \($0)" })
        var asked: [Int] = []
        func describe(_ prompt: String, _ tabs: Int) throws -> [TidyTabs.Sorted] {
            asked.append(tabs)
            if prompt.contains("refused") { throw Refused() }
            return titles(prompt).enumerated().map { .init(tab: $0.offset, subject: $0.element, group: "Kept") }
        }
        let proposals = try await TidyTabs.sorted(request, describe: describe, name: { _, _, _ in [] }, meanings: { _ in [] }, ends: { $0 is Gone })
        #expect(asked == [12, 6, 6] && proposals.map(\.tabs) == (0..<6).map { [$0] })
        await #expect(throws: Refused.self) {
            _ = try await TidyTabs.sorted(self.request(["refused"]), describe: describe, name: { _, _, _ in [] }, meanings: { _ in [] }, ends: { $0 is Gone })
        }
        asked = []
        await #expect(throws: Gone.self) {
            _ = try await TidyTabs.sorted(request, describe: { _, tabs in asked.append(tabs); throw Gone() }, name: { _, _, _ in [] }, meanings: { _ in [] }, ends: { $0 is Gone })
        }
        #expect(asked == [12])
    }

    /// The parts call one thing by two names, and two things by one.
    @Test func partsAreJoinedByWhatTheyMean() async throws {
        // Three topics over 30 tabs: 15 in each question.
        let topics = ["rust", "bread", "fonts"], all = (0..<30).map { "\(topics[$0 % 3]) \($0)" }
        let names = { (title: String) -> String in
            let first = Int(title.split(separator: " ")[1])! < 15
            return title.hasPrefix("rust") ? first ? "Rust" : "Systems" : title.hasPrefix("bread") ? first ? "Baking" : "Sourdough" : "Rust"
        }
        let directions: [String: [Float]] = ["rust": [1, 0, 0], "bread": [0, 1, 0], "fonts": [0, 0, 1]]
        let plan = try await groups(request(all), group: names, split: { $0.hasPrefix("fonts") ? "Fonts" : $0.hasPrefix("rust") ? "Rust" : nil }) { texts in
            texts.map { directions[String($0[0].prefix { $0 != " " })] }
        }
        #expect(plan.newGroups.map { Set($0.tabs.map { all[$0].prefix(4) }).count } == [1, 1, 1])
        #expect(plan.newGroups.map(\.tabs.count) == [10, 10, 10])
        #expect(Set(plan.newGroups.map { TidyTabs.key($0.name) }).count == 3)
        // Without the word space the names have to do.
        let named = try await groups(request(all)) { $0.hasPrefix("bread") ? "Baking" : "Other things" }
        #expect(named.newGroups.map(\.tabs.count) == [20, 10])
    }

    @Test func twoClustersNeverShareAName() {
        let tabs = [(group: "Programming", subject: "Go tutorial"), (group: "Programming", subject: "Go tour"), (group: "Go", subject: "Go book")]
        #expect(TidyTabs.clusterName(tabs, taken: []) == "Programming")
        #expect(TidyTabs.clusterName(tabs, taken: ["programming"]) == "Go")
        #expect(TidyTabs.clusterName(Array(tabs.prefix(2)), taken: ["programming"]) == "Go tutorial")
    }

    /// The model may call the group something else than the person does.
    @Test func aTabBesideAKnownOneJoinsItsGroup() async throws {
        let trip = TidyTabs.ExistingGroup(id: UUID(), name: "Lisbon"), other = TidyTabs.ExistingGroup(id: UUID(), name: "Work")
        var request = request(["Belém Tower", "Tokio", "Sintra by train"], existing: [trip, other])
        request.members = [.init(group: trip.id, tab: .init(id: UUID(), title: "Portugal guide", host: "")), .init(group: other.id, tab: .init(id: UUID(), title: "Invoices", host: ""))]
        let plan = try await groups(request) { $0 == "Tokio" ? "Rust" : $0 == "Invoices" ? "Finance" : "Portugal Trip" }
        #expect(plan == .init(newGroups: [], joins: [trip.id: [0, 2]]))
    }

    @Test func aSplitViewReadsAsItsPanes() {
        #expect(TidyTabs.title(panes: ["Freenet 1.0", "Freenet 1.0", "Tor"]) == "Freenet 1.0 / Tor")
        #expect(TidyTabs.title(panes: ["Freenet", "Freenet"]) == "Freenet")
        #expect(TidyTabs.title(panes: []).isEmpty)
        #expect(TidyTabs.title(panes: [String(repeating: "a", count: 200), String(repeating: "b", count: 200)]).count <= TidyTabs.maximumTitleLength + 3)
    }

    @Test func aLongLineIsCutForTheQuestion() {
        let tab = TidyTabs.Tab(id: UUID(), title: "Overview", host: "")
        let request = TidyTabs.request(tabs: [tab], existingGroups: [])!.describing { _ in String(repeating: "word ", count: 500) }
        #expect(request.describesTabs && request.tabs[0].about.utf8.count <= 600)
        #expect(TidyTabs.describingPrompt(request.tabs[...]).split(separator: "\n").last!.count < 120)
    }
}
