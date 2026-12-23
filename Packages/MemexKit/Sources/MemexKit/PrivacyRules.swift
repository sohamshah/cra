import Foundation

/// How much of a site is remembered.
public enum Remembering: String, Codable, CaseIterable, Sendable, Comparable {
    /// Nothing: no visit, no title, no text.
    case never
    /// That it was visited, when and for how long, but not what the page said.
    case visitsOnly
    /// The page's text as well.
    case everything

    private var rank: Int { switch self { case .never: 0; case .visitsOnly: 1; case .everything: 2 } }
    public static func < (a: Self, b: Self) -> Bool { a.rank < b.rank }
}

/// The user's rules (`memex-rules.json` in the data folder), on top of the built-in ones. A host rule covers its
/// subdomains and may name a path: `example.com`, `example.com/private`. `=example.com` is that host alone.
public struct PrivacyRules: Codable, Equatable, Sendable {
    public var never: [String] = []
    public var visitsOnly: [String] = []
    /// Remembered in full whatever a built-in rule says.
    public var everything: [String] = []
    /// Substrings of an address, read as it is and percent-decoded, that keep a page out.
    public var neverContaining: [String] = []
    /// Substrings of a title or a search that keep it out.
    public var neverMentioning: [String] = []

    public init(never: [String] = [], visitsOnly: [String] = [], everything: [String] = [], neverContaining: [String] = [], neverMentioning: [String] = []) {
        (self.never, self.visitsOnly, self.everything) = (never, visitsOnly, everything)
        (self.neverContaining, self.neverMentioning) = (neverContaining, neverMentioning)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        never = try c.decodeIfPresent([String].self, forKey: .never) ?? []
        visitsOnly = try c.decodeIfPresent([String].self, forKey: .visitsOnly) ?? []
        everything = try c.decodeIfPresent([String].self, forKey: .everything) ?? []
        neverContaining = try c.decodeIfPresent([String].self, forKey: .neverContaining) ?? []
        neverMentioning = try c.decodeIfPresent([String].self, forKey: .neverMentioning) ?? []
    }

    /// First labels of a host that only signs people in.
    static let signInLabels: Set<String> = [
        "id", "auth", "login", "logins", "signin", "signup", "sso", "identity", "authenticator", "authenticate", "account", "accounts",
        "oauth", "okta", "idp", "clerk", "secure-login", "passport",
    ]
    static let signInHosts = ["b2clogin.com", "auth0.com", "okta.com", "onelogin.com", "duosecurity.com", "microsoftonline.com", "login.gov", "id.me"]
    /// Letters and money: the visit is worth keeping, the text is not worth the risk. `everything` turns one back on.
    static let quietHosts = [
        "mail.google.com", "outlook.live.com", "outlook.office.com", "outlook.office365.com", "mail.yahoo.com", "mail.proton.me",
        "app.fastmail.com", "mail.superhuman.com", "messages.google.com", "web.whatsapp.com", "web.telegram.org",
        "chase.com", "bankofamerica.com", "wellsfargo.com", "citi.com", "capitalone.com", "americanexpress.com", "usbank.com", "schwab.com",
        "fidelity.com", "vanguard.com", "robinhood.com", "coinbase.com", "paypal.com", "venmo.com", "mercury.com", "wise.com", "sofi.com",
        "irs.gov", "turbotax.intuit.com", "mychart.com", "1password.com", "lastpass.com", "bitwarden.com", "dashlane.com", "passwords.google.com",
    ]

    public func remembering(_ raw: String) -> Remembering { CompiledRules(self).remembering(raw) }

    /// Whether a title or a search names something kept out.
    public func keepsOut(text: String) -> Bool { CompiledRules(self).keepsOut(text: text) }

    public mutating func set(_ remembering: Remembering, host: String) {
        never.removeAll { $0 == host }
        visitsOnly.removeAll { $0 == host }
        everything.removeAll { $0 == host }
        switch remembering {
        case .never: never.append(host)
        case .visitsOnly: visitsOnly.append(host)
        case .everything: everything.append(host)
        }
    }

    /// The rules saved at `url`, none when there is no file. A file that is there but can't be read throws: carrying on
    /// without the user's rules would record what they keep out.
    public static func load(_ url: URL) throws -> PrivacyRules {
        guard FileManager.default.fileExists(atPath: url.path) else { return PrivacyRules() }
        return try JSONDecoder().decode(PrivacyRules.self, from: Data(contentsOf: url))
    }

    public func save(_ url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// The rules made ready for asking many times: going over a whole history asks tens of thousands.
struct CompiledRules: Sendable {
    /// Sites by host, looked up label by label; those with a path are few and gone through.
    private struct Sites: Sendable {
        var whole: Set<String> = [], alone: Set<String> = []
        var paths: [(site: String, alone: Bool, path: String)] = []

        init(_ rules: [String]) {
            for raw in rules {
                var rule = raw.lowercased().trimmingCharacters(in: .whitespaces)
                let single = rule.hasPrefix("=")
                if single { rule.removeFirst() }
                for prefix in ["https://", "http://", "www.", "*."] where rule.hasPrefix(prefix) { rule.removeFirst(prefix.count) }
                let parts = rule.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
                guard let site = parts.first.map(String.init), !site.isEmpty else { continue }
                let path = parts.count == 2 ? parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "/*")) : ""
                if !path.isEmpty { paths.append((site, single, "/" + path)) } else if single { alone.insert(site) } else { whole.insert(site) }
            }
        }

        func has(_ host: String, _ path: () -> String) -> Bool {
            if alone.contains(host) { return true }
            var rest = Substring(host)
            while true {
                if whole.contains(String(rest)) { return true }
                guard let dot = rest.firstIndex(of: ".") else { break }
                rest = rest[rest.index(after: dot)...]
            }
            guard !paths.isEmpty else { return false }
            let here = path()
            return paths.contains { rule in
                (host == rule.site || !rule.alone && host.hasSuffix("." + rule.site)) && (here == rule.path || here.hasPrefix(rule.path + "/"))
            }
        }
    }

    private let never: Sites, visitsOnly: Sites, everything: Sites
    private let containing: [[UInt8]], mentioning: [[UInt8]]
    private static let signIn = Sites(PrivacyRules.signInHosts), quiet = Sites(PrivacyRules.quietHosts)

    init(_ rules: PrivacyRules) {
        (never, visitsOnly, everything) = (Sites(rules.never), Sites(rules.visitsOnly), Sites(rules.everything))
        containing = rules.neverContaining.filter { !$0.isEmpty }.map { Array($0.lowercased().utf8) }
        mentioning = rules.neverMentioning.filter { !$0.isEmpty }.map { Array($0.lowercased().utf8) }
    }

    /// Over bytes: String's own search weighs every character's canonical form, a hundred times the work.
    private static func has(_ text: String, any needles: [[UInt8]]) -> Bool {
        guard !needles.isEmpty else { return false }
        var text = text
        return text.withUTF8 { bytes in
            needles.contains { needle in memmem(bytes.baseAddress, bytes.count, needle, needle.count) != nil }
        }
    }

    func remembering(_ raw: String) -> Remembering {
        guard let address = PageAddress(raw) else { return .never }
        let low = raw.lowercased()
        if Self.has(low, any: containing) { return .never }
        if low.utf8.contains(UInt8(ascii: "%")), let decoded = low.removingPercentEncoding, Self.has(decoded, any: containing) { return .never }
        let host = address.host
        let path = { (URLComponents(string: raw)?.path ?? "/").lowercased() }
        if never.has(host, path) { return .never }
        if everything.has(host, path) { return .everything }
        let labels = host.split(separator: ".")
        if labels.count > 2, PrivacyRules.signInLabels.contains(String(labels[0])) { return .never }
        if Self.signIn.has(host, path) { return .never }
        if visitsOnly.has(host, path) || Self.quiet.has(host, path) { return .visitsOnly }
        return .everything
    }

    func keepsOut(text: String) -> Bool { Self.has(text.lowercased(), any: mentioning) }
}
