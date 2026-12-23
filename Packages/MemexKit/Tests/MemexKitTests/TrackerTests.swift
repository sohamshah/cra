import Foundation
import Testing
@testable import MemexKit

@Suite struct TrackerTests {
    let tab = UUID(), other = UUID()
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    func visits(_ outputs: [VisitTracker.Output]) -> [MemexStore.NewVisit] { outputs.compactMap { if case .visit(let v) = $0 { v } else { nil } } }
    func page(_ address: String, _ title: String = "") -> VisitTracker.Page { .init(address: address, title: title) }

    @Test func aLinkRemembersWhereItCameFrom() throws {
        var t = VisitTracker()
        let a = try #require(visits(t.arrived(tab, at: page("https://a.com/1"), now: start)).first)
        let b = try #require(visits(t.arrived(tab, at: page("https://b.com/2"), now: start + 5)).first)
        #expect(a.arrival == .typed && a.from == nil)
        #expect(b.arrival == .link && b.from == a.id && b.id > a.id)
        t.willLoadTyped(tab)
        let c = try #require(visits(t.arrived(tab, at: page("https://c.com/3"), now: start + 9)).first)
        #expect(c.arrival == .typed && c.from == nil)
    }

    @Test func aTabOpenedFromALinkKnowsItsOpener() throws {
        var t = VisitTracker()
        let a = try #require(visits(t.arrived(tab, at: page("https://a.com/1"), now: start)).first)
        t.opened(other, from: tab)
        let b = try #require(visits(t.arrived(other, at: page("https://b.com/2"), now: start + 1)).first)
        #expect(b.arrival == .opened && b.from == a.id)
    }

    @Test func backIsNotANewLink() throws {
        var t = VisitTracker()
        _ = t.arrived(tab, at: page("https://a.com/1"), now: start)
        _ = t.arrived(tab, at: page("https://a.com/2"), now: start + 1)
        #expect(visits(t.arrived(tab, at: page("https://a.com/1"), now: start + 2)).first?.arrival == .back)
        #expect(visits(t.arrived(tab, at: page("https://a.com/3"), now: start + 3)).first?.arrival == .link)
    }

    @Test func aReloadIsNoVisitAndTheAppsOwnChangeIsWithin() {
        var t = VisitTracker()
        _ = t.arrived(tab, at: page("https://a.com/1"), now: start)
        #expect(t.arrived(tab, at: page("https://www.a.com/1/#x", "Title"), now: start + 1) == [.retitle(address: "https://www.a.com/1/#x", title: "Title")])
        #expect(visits(t.arrived(tab, at: page("https://a.com/2"), within: true, now: start + 2)).first?.arrival == .within)
    }

    @Test func timeIsWrittenInPartsAndTheRestWhenLeaving() {
        var t = VisitTracker()
        let id = visits(t.arrived(tab, at: page("https://a.com/1"), now: start))[0].id
        var outputs: [VisitTracker.Output] = []
        for _ in 0..<5 { outputs += t.looked(at: tab, for: 5, depth: 0.4) }
        #expect(outputs == [.read(tab: tab, address: "https://a.com/1"), .spent(visit: id, seconds: 20, depth: 0.4)])
        #expect(t.closed(tab) == [.spent(visit: id, seconds: 5, depth: 0.4)])
        #expect(t.looked(at: tab, for: 5).isEmpty)
    }

    @Test func aSleepingMacIsntReading() {
        var t = VisitTracker()
        let id = visits(t.arrived(tab, at: page("https://a.com/1"), now: start))[0].id
        _ = t.looked(at: tab, for: 8 * 3600)
        #expect(t.closed(tab) == [.spent(visit: id, seconds: VisitTracker.longestTick, depth: 0)])
    }

    @Test func theBrowsersOwnPageBreaksTheTrail() {
        var t = VisitTracker()
        _ = t.arrived(tab, at: page("https://a.com/1"), now: start)
        #expect(visits(t.arrived(tab, at: page("cra://settings"), now: start + 1)).isEmpty)
        #expect(visits(t.arrived(tab, at: page("https://b.com/"), now: start + 2)).first?.from == nil)
    }

    @Test func flushingTwiceWritesOnce() {
        var t = VisitTracker()
        _ = t.arrived(tab, at: page("https://a.com/1"), now: start)
        _ = t.looked(at: tab, for: 5)
        #expect(t.flush().count == 1)
        #expect(t.flush().isEmpty)
    }
}
