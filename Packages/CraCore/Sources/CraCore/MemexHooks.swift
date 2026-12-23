import Foundation

/// What this fork goes by. The name and the identifiers are here, in `CRA_BUNDLE_ID` of scripts/memex.sh and in
/// `Command.defaultFolder` (MemexKit); the module stays Cra so upstream's changes keep merging.
public enum ForkIdentity {
    public static let name = "Memex"
    public static let bundleID = "com.sohamshah.memex"
    /// Under Application Support: its own, so an installed Cra and this never share a profile.
    public static let dataFolder = "Memex"
    public static let keychainService = "com.sohamshah.memex.assistant"
}

/// Where Memex, this fork's knowledge graph, is told of what the browser does. Upstream's files call these closures and
/// know nothing else of it, so a merge from upstream meets a line here and there. Unset (in tests), nothing happens.
@MainActor
public enum MemexHooks {
    /// A page loaded in a tab, or changed its own address (`within`). Never called for an Incognito page.
    public static var arrived: ((_ tab: UUID, _ url: String, _ title: String, _ within: Bool) -> Void)?
    /// An address was typed for the tab: no page led to the next one.
    public static var typed: ((_ tab: UUID) -> Void)?
    /// Looks up what is typed in the command bar, and calls back once `remembered` has an answer for it.
    public static var look: ((_ query: String, _ done: @escaping @MainActor () -> Void) -> Void)?
    /// Remembered pages for what is typed in the command bar, best first: what the last look found.
    public static var remembered: ((_ query: String) -> [Remembered])?
    /// The address that asks Memex what is typed, nil for what isn't a question worth asking.
    public static var askURL: ((_ query: String) -> String?)?

    public struct Remembered: Equatable, Sendable {
        public let title: String
        public let url: String
        public init(title: String, url: String) { (self.title, self.url) = (title, url) }
    }
}

/// The addresses of Memex's own pages: `memex://search?q=attention`, `memex://name?id=12`.
public struct MemexAddress: Equatable, Sendable {
    public static let scheme = "memex"
    public enum Page: String, CaseIterable, Sendable { case today, search, ask, graph, names, name, page, notes, later, settings }

    public var page: Page
    public var query: String
    public var id: Int64?
    /// Proof that the browser made this address. Without it a question is filled in and not asked: a website can open
    /// an address too, and must not put questions to the user's memory.
    public var pass: String

    public init(_ page: Page, query: String = "", id: Int64? = nil, pass: String = "") {
        (self.page, self.query, self.id, self.pass) = (page, query, id, pass)
    }

    public init?(_ url: String) {
        guard Self.matches(url), let parts = URLComponents(string: url) else { return nil }
        page = parts.host.flatMap { Page(rawValue: $0.lowercased()) } ?? .today
        func value(_ name: String) -> String { parts.queryItems?.first { $0.name == name }?.value ?? "" }
        (query, id, pass) = (value("q"), Int64(value("id")), value("pass"))
    }

    public static func matches(_ url: String) -> Bool { url.lowercased().hasPrefix("\(scheme)://") }

    public var url: String {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = page.rawValue
        var items: [URLQueryItem] = []
        if !query.isEmpty { items.append(.init(name: "q", value: query)) }
        if let id { items.append(.init(name: "id", value: String(id))) }
        if !pass.isEmpty { items.append(.init(name: "pass", value: pass)) }
        if !items.isEmpty { parts.queryItems = items }
        return parts.string ?? "\(Self.scheme)://\(page.rawValue)"
    }
}
