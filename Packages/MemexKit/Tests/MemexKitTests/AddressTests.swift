import Foundation
import Testing
@testable import MemexKit

@Suite struct AddressTests {
    @Test(arguments: [
        ("https://www.Example.com/Path/?utm_source=x&b=2#part", "https://example.com/Path?b=2"),
        ("http://example.com:80", "http://example.com/"),
        ("https://example.com:8443/a/", "https://example.com:8443/a"),
        ("https://app.test/#/inbox", "https://app.test/#/inbox"),
        ("https://www.google.com/search?q=swift+actors&sca_esv=1&ved=2", "https://google.com/search?q=swift+actors"),
        ("https://example.com/a%20b?q=%C3%A9", "https://example.com/a%20b?q=%C3%A9"),
    ]) func onePageHasOneKey(raw: String, key: String) { #expect(PageAddress(raw)?.key == key) }

    @Test(arguments: ["about:blank", "cra://settings", "chrome-extension://abc/x.html", "data:text/html,hi", "javascript:void(0)", "blob:https://a.com/1", "", "https://", "file:///"])
    func whatIsNoPageHasNone(raw: String) { #expect(PageAddress(raw) == nil) }

    @Test(arguments: [
        ("https://github.com/karpathy/nanoGPT", PageKind.code), ("https://arxiv.org/abs/1706.03762", .paper), ("https://arxiv.org/pdf/1706.03762", .paper),
        ("https://www.youtube.com/watch?v=abc", .video), ("https://claude.ai/chat/123", .conversation), ("https://claude.ai/public/artifacts/1", .artifact),
        ("https://docs.google.com/document/d/1/edit", .document), ("https://mail.google.com/mail/u/0/#inbox", .mail), ("https://news.ycombinator.com/item?id=1", .social),
        ("https://example.com/", .home), ("https://example.com/post", .page), ("https://example.com/report.pdf", .pdf), ("https://duckduckgo.com/?q=cats", .search),
        ("file:///Users/me/plan.html", .artifact),
    ]) func theAddressSaysWhatItIs(raw: String, kind: PageKind) { #expect(PageAddress(raw)?.kind == kind) }

    @Test func searchesAreRead() {
        #expect(SearchAddress("https://www.google.com/search?q=swift+%22data+race%22&hl=en")?.query == "swift \"data race\"")
        #expect(SearchAddress("https://www.google.co.uk/search?q=tea")?.engine == "Google")
        #expect(SearchAddress("https://www.google.com/maps?q=tea") == nil)
        #expect(SearchAddress("https://google.evil.example.com/search?q=tea") == nil)
        #expect(SearchAddress("https://www.google.com/search?q=") == nil)
    }
}

@Suite struct PrivacyTests {
    let rules = PrivacyRules(never: ["secret.com", "code.com/team-x", "=alone.com"], visitsOnly: ["quiet.com"], everything: ["accounts.fine.com"],
                             neverContaining: ["/jira/", "client a"], neverMentioning: ["project x"])

    @Test(arguments: [
        ("https://secret.com/a", Remembering.never), ("https://sub.secret.com", .never), ("https://notsecret.com", .everything),
        ("https://code.com/team-x/repo", .never), ("https://code.com/team-xyz", .everything), ("https://code.com/other", .everything),
        ("https://www.alone.com/a", .never), ("https://docs.alone.com/a", .everything),
        ("https://quiet.com/a", .visitsOnly), ("https://accounts.google.com/signin", .never), ("https://accounts.fine.com/", .everything),
        ("https://login.example.com/", .never), ("https://id.com/", .everything), ("https://mail.google.com/mail/u/0", .visitsOnly),
        ("https://a.com/jira/1", .never), ("https://a.com/go?to=Client%20A", .never), ("https://tenant.b2clogin.com/x", .never), ("cra://settings", .never),
    ]) func aRuleCoversItsSite(address: String, level: Remembering) { #expect(rules.remembering(address) == level) }

    @Test func aTitleCanKeepAPageOut() { #expect(rules.keepsOut(text: "Notes on Project X")); #expect(!PrivacyRules().keepsOut(text: "anything")) }

    @Test func rulesThatCantBeReadStopRatherThanVanish() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("rules-\(UUID()).json")
        #expect(try PrivacyRules.load(file) == PrivacyRules())
        try rules.save(file)
        #expect(try PrivacyRules.load(file) == rules)
        try Data("{ broken".utf8).write(to: file)
        #expect(throws: (any Error).self) { try PrivacyRules.load(file) }
        try Data(#"{"never":["only.com"]}"#.utf8).write(to: file)
        #expect(try PrivacyRules.load(file).never == ["only.com"])
    }

    @Test func aSiteHasOneRule() {
        var rules = PrivacyRules(never: ["a.com"])
        rules.set(.visitsOnly, host: "a.com")
        #expect(rules.never.isEmpty && rules.visitsOnly == ["a.com"])
    }
}

@Suite struct SubjectTests {
    @Test(arguments: [
        ("Gnosticism - Wikipedia", "en.wikipedia.org", "Gnosticism"),
        ("Quickstart - Lumen", "getlumen.example", "Quickstart"),
        ("All-Attention Transformer | Hacker News", "news.ycombinator.com", "All-Attention Transformer"),
        ("Meet the new model - IBM Research", "research.ibm.com", "Meet the new model"),
        ("Paper page - Learning to Rest", "huggingface.co", "Learning to Rest"),
        ("GitHub - owner/repo: A thing · GitHub", "github.com", "owner/repo: A thing"),
        ("State - of - the art", "example.org", "State - of - the art"),
        ("Wikipedia", "en.wikipedia.org", "Wikipedia"),
    ]) func leavesOutTheSitesName(title: String, host: String, subject: String) { #expect(PageAddress.subject(of: title, host: host) == subject) }
}
