import Foundation

/// Where Blas, this fork's knowledge graph, is told of what the browser does. Upstream's files call these closures and
/// know nothing else of it, so a merge from upstream meets a line here and there. Unset (in tests), nothing happens.
@MainActor
public enum BlasHooks {
    /// A page loaded in a tab, or changed its own address (`within`), in this profile (nil is Default). Never called for an
    /// Incognito page.
    public static var arrived: ((_ tab: UUID, _ url: String, _ title: String, _ within: Bool, _ profile: UUID?) -> Void)?
    /// A tab's page didn't come: `status` is the server's refusal (404), or below zero why there was no answer at all
    /// (Chromium's net error). Never called for an Incognito page.
    public static var missed: ((_ tab: UUID, _ url: String, _ status: Int) -> Void)?
    /// An address was typed for the tab: no page led to the next one.
    public static var typed: ((_ tab: UUID) -> Void)?
    /// Looks up what is typed in the command bar of a window with this profile (nil is Default), and calls back once
    /// `remembered` has an answer for it.
    public static var look: ((_ query: String, _ profile: UUID?, _ done: @escaping @MainActor () -> Void) -> Void)?
    /// Remembered pages for what is typed in the command bar, best first: what the last look found,
    /// where it was for this profile.
    public static var remembered: ((_ query: String, _ profile: UUID?) -> [Remembered])?
    /// What each of these pages is about, in a line, where this profile (nil is Default) has read it. Tidy sorts tabs by it.
    public static var abouts: ((_ urls: [String], _ profile: UUID?) async -> [String: String])?
    /// What each group of texts means, as one direction in Apple's on-device word space. nil where none of its words are known.
    public static var meanings: ((_ texts: [[String]]) async -> [[Float]?])?
    /// The address that asks Blas what is typed, nil for what isn't a question worth asking.
    public static var askURL: ((_ query: String) -> String?)?

    public struct Remembered: Equatable, Sendable {
        public let title: String
        public let url: String
        public init(title: String, url: String) { (self.title, self.url) = (title, url) }
    }
}

/// A page that didn't come although it is remembered, and what to say of it.
public enum BlasLoss: Equatable, Sendable {
    /// The Mac has no network; the server says that the page isn't there; anything else.
    case offline, gone, failed

    /// nil where nothing is lost: a load the user stopped or a filter blocked, a page that wants a sign-in or refuses.
    public init?(status: Int) {
        switch status {
        case -106: self = .offline
        case 404, 410: self = .gone
        case 451, 500...599: self = .failed
        // ERR_ABORTED, ERR_NETWORK_ACCESS_DENIED, and those for a request that was blocked.
        case -3, -10, -29 ... -20: return nil
        case ..<0: self = .failed
        default: return nil
        }
    }

    public var title: String {
        switch self { case .offline: "You are offline"; case .gone: "This page may be gone"; case .failed: "This page did not load" }
    }
}

/// The addresses of Blas's own pages: `blas://search?q=attention`, `blas://name?id=12`.
public struct BlasAddress: Equatable, Sendable {
    public static let scheme = "blas"
    public enum Page: String, CaseIterable, Sendable { case today, layers, search, ask, graph, names, name, page, copy, notes, later, settings }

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
