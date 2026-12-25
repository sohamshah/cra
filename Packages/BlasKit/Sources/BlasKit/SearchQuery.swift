import Foundation

/// What was typed into the search field: words, "exact phrases", -unwanted words, and filters such as `site:arxiv.org`,
/// `kind:paper`, `since:2w`, `before:2026-01-01`, `space:Work`, `is:starred`, `is:unread`, `about:"attention"`.
public struct SearchQuery: Equatable, Sendable {
    public var words: [String] = []
    public var phrases: [String] = []
    public var unwanted: [String] = []
    public var site: String?
    public var kind: PageKind?
    public var space: String?
    public var entity: String?
    public var since: Date?
    public var before: Date?
    public var starred = false
    /// Opened, never looked at for long.
    public var unread = false
    public var noted = false
    /// Only pages opened in this profile ("" is Default), and those that came from elsewhere and no profile opened. Never
    /// typed: the command bar asks for its own window's, as each profile keeps its history to itself.
    public var profile: String?

    /// The words as a question, for the search by meaning.
    public var text: String { (words + phrases).joined(separator: " ") }
    public var hasWords: Bool { !words.isEmpty || !phrases.isEmpty }
    public var hasFilters: Bool {
        site != nil || kind != nil || space != nil || entity != nil || since != nil || before != nil || starred || unread || noted
    }

    public init() {}

    public init(_ raw: String, now: Date = Date(), calendar: Calendar = .current) {
        for token in Self.tokens(raw) {
            let parts = token.text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if !token.quoted, parts.count == 2, !parts[1].isEmpty, take(parts[0].lowercased(), parts[1], now: now, calendar: calendar) { continue }
            if token.quoted { phrases.append(token.text) }
            else if token.text.hasPrefix("-"), token.text.count > 1 { unwanted.append(String(token.text.dropFirst())) }
            else { words.append(token.text) }
        }
    }

    private mutating func take(_ name: String, _ value: String, now: Date, calendar: Calendar) -> Bool {
        switch name {
        case "site", "host", "domain": site = value.lowercased().replacingOccurrences(of: "www.", with: "")
        case "kind", "type":
            let wanted = value.lowercased()
            guard let known = PageKind(rawValue: wanted) ?? PageKind(rawValue: String(wanted.dropLast())) else { return false }
            kind = known
        case "space": space = value
        case "about", "topic", "entity", "person": entity = value
        case "since", "after":
            guard let date = Self.date(value, now: now, calendar: calendar) else { return false }
            since = date
        case "before", "until":
            guard let date = Self.date(value, now: now, calendar: calendar) else { return false }
            before = date
        case "is", "has":
            switch value.lowercased() {
            case "starred", "star": starred = true
            case "unread": unread = true
            case "noted", "note", "notes", "highlight", "highlights": noted = true
            default: return false
            }
        default: return false
        }
        return true
    }

    /// `2w`, `3d`, `6m`, `1y`, `today`, `yesterday`, `2026`, `2026-03`, `2026-03-14`.
    static func date(_ raw: String, now: Date, calendar: Calendar) -> Date? {
        let text = raw.lowercased()
        let today = calendar.startOfDay(for: now)
        switch text {
        case "today": return today
        case "yesterday": return calendar.date(byAdding: .day, value: -1, to: today)
        case "week": return calendar.date(byAdding: .day, value: -7, to: today)
        case "month": return calendar.date(byAdding: .month, value: -1, to: today)
        case "year": return calendar.date(byAdding: .year, value: -1, to: today)
        default: break
        }
        if let unit = text.last, let count = Int(text.dropLast()), count >= 0, count < 1000 {
            switch unit {
            case "h": return now.addingTimeInterval(-Double(count) * 3600)
            case "d": return calendar.date(byAdding: .day, value: -count, to: today)
            case "w": return calendar.date(byAdding: .day, value: -7 * count, to: today)
            case "m": return calendar.date(byAdding: .month, value: -count, to: today)
            case "y": return calendar.date(byAdding: .year, value: -count, to: today)
            default: break
            }
        }
        let numbers = text.split(separator: "-").map { Int($0) }
        guard !numbers.contains(nil), let year = numbers.first ?? nil, (1990...2200).contains(year), numbers.count <= 3 else { return nil }
        let month = numbers.count > 1 ? numbers[1]! : 1, day = numbers.count > 2 ? numbers[2]! : 1
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    private static func tokens(_ raw: String) -> [(text: String, quoted: Bool)] {
        var found: [(String, Bool)] = [], current = "", quoted = false, wasQuoted = false
        func end() {
            let text = current.trimmingCharacters(in: .whitespaces)
            // site:"a b" keeps its filter; "a b" alone is a phrase.
            if !text.isEmpty { found.append((text, wasQuoted)) }
            current = ""
            wasQuoted = false
        }
        for character in raw.map({ "“”".contains($0) ? "\"" : $0 }) {
            if character == "\"" {
                if !quoted, current.isEmpty { wasQuoted = true }
                quoted.toggle()
                if !quoted { end() }
            } else if character.isWhitespace, !quoted { end() } else { current.append(character) }
        }
        end()
        return found
    }

    /// The FTS5 expression, nil without words. `all`: every word must be there; else any of them.
    func match(all: Bool) -> String? {
        func quote(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        func searchable(_ text: String) -> Bool { text.contains { $0.isLetter || $0.isNumber } }
        var terms = phrases.filter(searchable).map(quote)
        let plain = words.filter(searchable)
        // "how do I renew a passport" is about renewing and passports.
        let telling = plain.filter { !Embedder.common.contains($0.lowercased()) }
        let used = telling.isEmpty ? plain : telling
        for (index, word) in used.enumerated() {
            // The last word may still be being typed.
            terms.append(quote(word) + (index == used.count - 1 && word.count > 1 ? "*" : ""))
        }
        guard !terms.isEmpty else { return nil }
        var expression = "(" + terms.joined(separator: all ? " AND " : " OR ") + ")"
        for word in unwanted.filter(searchable) { expression += " NOT \(quote(word))" }
        return expression
    }
}
