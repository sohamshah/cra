import Foundation

/// Follows every tab from page to page and works out the visits: which page led to which, and how long each was really
/// looked at. It decides; `Output` says what to write.
public struct VisitTracker: Sendable {
    public enum Output: Equatable, Sendable {
        case visit(MemexStore.NewVisit)
        case spent(visit: Int64, seconds: Double, depth: Double)
        case retitle(address: String, title: String)
        /// Read the page in this tab now: it has been looked at for a while.
        case read(tab: UUID, address: String)
    }

    public struct Page: Sendable, Equatable {
        public var address: String
        public var title: String
        public var space: String
        public var folder: String
        public var profile: String
        public init(address: String, title: String, space: String = "", folder: String = "", profile: String = "") {
            (self.address, self.title, self.space, self.folder, self.profile) = (address, title, space, folder, profile)
        }
    }

    private struct Tab: Sendable {
        var visit: Int64
        var key: String
        var address: String
        /// Pages this tab has been on, oldest first, for telling Back from a link.
        var trail: [(key: String, visit: Int64)]
        var looked: Double = 0
        var unsaved: Double = 0
        var depth: Double = 0
        var savedDepth: Double = 0
        var nextReading = 0
    }

    private var tabs: [UUID: Tab] = [:]
    /// Where a tab opened from a link came from, until its first page is recorded.
    private var openers: [UUID: Int64] = [:]
    private var typed: Set<UUID> = []
    private var lastID: Int64 = 0

    /// Seconds looked at after which a page is read: once settled, and again as long pages load more or a chat grows.
    static let readings: [Double] = [4, 45, 240, 900, 2400]
    static let saveEvery = 20.0
    /// Longest stretch one tick may add: a sleeping Mac isn't reading.
    static let longestTick = 15.0

    public init() {}

    /// Ids order visits by time and are known before the database has the row, so the next page can name this one.
    private mutating func newID(_ now: Date) -> Int64 {
        lastID = max(lastID + 1, Int64(now.timeIntervalSince1970 * 1000) * 1000)
        return lastID
    }

    /// The tabs being followed.
    public var tracked: [UUID] { Array(tabs.keys) }
    public func visit(in tab: UUID) -> Int64? { tabs[tab]?.visit }
    public func address(in tab: UUID) -> String? { tabs[tab]?.address }

    /// A link in `source` opened `tab`.
    public mutating func opened(_ tab: UUID, from source: UUID) {
        if let visit = tabs[source]?.visit { openers[tab] = visit }
    }

    /// The address was typed, picked in the command bar or sent by another app: no page led to it.
    public mutating func willLoadTyped(_ tab: UUID) { typed.insert(tab) }

    /// A page is showing in `tab`. `within`: the page changed its own address. `restored`: a tab kept from before.
    public mutating func arrived(_ tab: UUID, at page: Page, within: Bool = false, restored: Bool = false, now: Date) -> [Output] {
        guard let address = PageAddress(page.address) else {
            // The browser's own page: whatever comes next wasn't reached from the one before.
            let last = leave(tab)
            tabs[tab] = nil
            typed.remove(tab)
            return last
        }
        let wasTyped = typed.remove(tab) != nil
        if let current = tabs[tab], current.key == address.key {
            // A reload, or the end of a load whose address was already told.
            tabs[tab]?.address = page.address
            return page.title.isEmpty ? [] : [.retitle(address: page.address, title: page.title)]
        }
        var outputs = leave(tab)
        let before = tabs[tab]
        let id = newID(now)
        let arrival: Arrival
        let from: Int64?
        var trail = before?.trail ?? []
        if let before {
            if wasTyped {
                (arrival, from) = (.typed, nil)
            } else if let place = trail.dropLast().lastIndex(where: { $0.key == address.key }) {
                (arrival, from) = (.back, before.visit)
                trail = Array(trail.prefix(place))
            } else {
                (arrival, from) = (within ? .within : .link, before.visit)
            }
        } else if let opener = openers.removeValue(forKey: tab) {
            (arrival, from) = (.opened, opener)
        } else {
            (arrival, from) = (restored ? .returned : .typed, nil)
        }
        trail.append((address.key, id))
        if trail.count > 50 { trail.removeFirst(trail.count - 50) }
        tabs[tab] = Tab(visit: id, key: address.key, address: page.address, trail: trail)
        outputs.append(.visit(.init(id: id, address: page.address, title: page.title, at: now, arrival: arrival, from: from,
                                    tab: tab.uuidString, space: page.space, folder: page.folder, profile: page.profile)))
        return outputs
    }

    public mutating func retitled(_ tab: UUID, title: String) -> [Output] {
        guard let current = tabs[tab], !title.isEmpty else { return [] }
        return [.retitle(address: current.address, title: title)]
    }

    /// `tab` was in front, the browser active and somebody there, for `seconds` since the last tick.
    public mutating func looked(at tab: UUID, for seconds: Double, depth: Double = 0) -> [Output] {
        guard var current = tabs[tab] else { return [] }
        let seconds = min(max(0, seconds), Self.longestTick)
        current.looked += seconds
        current.unsaved += seconds
        current.depth = max(current.depth, min(1, depth))
        var outputs: [Output] = []
        if current.unsaved >= Self.saveEvery {
            outputs.append(.spent(visit: current.visit, seconds: current.unsaved, depth: current.depth))
            current.unsaved = 0
            current.savedDepth = current.depth
        }
        if current.nextReading < Self.readings.count, current.looked >= Self.readings[current.nextReading] {
            while current.nextReading < Self.readings.count, current.looked >= Self.readings[current.nextReading] { current.nextReading += 1 }
            outputs.append(.read(tab: tab, address: current.address))
        }
        tabs[tab] = current
        return outputs
    }

    /// The page in `tab` is left: what wasn't written yet.
    private mutating func leave(_ tab: UUID) -> [Output] {
        guard var current = tabs[tab], current.unsaved > 0 || current.depth > current.savedDepth else { return [] }
        let output = Output.spent(visit: current.visit, seconds: current.unsaved, depth: current.depth)
        current.unsaved = 0
        current.savedDepth = current.depth
        tabs[tab] = current
        return [output]
    }

    public mutating func closed(_ tab: UUID) -> [Output] {
        let last = leave(tab)
        tabs[tab] = nil
        openers[tab] = nil
        typed.remove(tab)
        return last
    }

    /// Everything not written yet, before the browser quits or sleeps.
    public mutating func flush() -> [Output] { Array(tabs.keys).flatMap { leave($0) } }
}
