import Foundation
import Testing
@testable import MemexKit

@Suite struct PageTextTests {
    @Test func readsTheArticleAndLeavesTheRest() throws {
        let filler = String(repeating: "The tide pulls sand off the beach in winter and gives it back by June. ", count: 8)
        let page = try #require(PageText.html("""
            <!doctype html><html lang="en"><head><title>Tides &amp; sand&#8230;</title><meta name="description" content="Where a beach goes">
            <meta content='Ann Lee' name='author'><script>if (a < b) { document.write("<p>never</p>") }</script></head>
            <body><nav><a href="/">Home</a> Menu</nav><!-- <p>hidden</p> --><main><h1>Tides</h1><p>\(filler)</p><p>5 < 6 and it&rsquo;s so.<br>Next line</p>
            <form><button>Subscribe</button></form></main><footer>© Beach Inc</footer></body></html>
            """))
        #expect(page.title == "Tides & sand…")
        #expect(page.about == "Where a beach goes")
        #expect(page.author == "Ann Lee")
        #expect(page.language == "en")
        #expect(page.text.hasPrefix("Tides\nThe tide pulls"))
        #expect(page.text.hasSuffix("5 < 6 and it’s so.\nNext line"))
        for left in ["never", "hidden", "Menu", "Subscribe", "Beach Inc"] { #expect(!page.text.contains(left)) }
    }

    @Test func aPasswordFieldMakesItUnreadable() {
        #expect(PageText.html("<p>Balance</p><input type=\"password\">") == nil)
        #expect(PageText.html("<p>Balance</p><input name=q type=PASSWORD>") == nil)
    }

    @Test(arguments: ["", "<", "<p", "<!--", "<script>", "a < b", "<p>x</p", "&#xZZ; &;", "<a href=\"x", "</"]) func brokenMarkupIsReadAsFarAsItGoes(source: String) {
        #expect(PageText.html(source) != nil)
    }

    @Test(arguments: ["https://arxiv.org/abs/2502.14822", "https://example.org/essays/on-sand", "https://news.ycombinator.com/item?id=45126572", "https://github.com/owner/repo"])
    func mayAskForPublicPages(address: String) { #expect(PageFetcher.mayAsk(for: address)) }

    @Test(arguments: [
        "http://localhost/x", "http://192.168.1.1/", "http://10.0.0.4/a", "http://printer.local/", "https://[::1]/", "http://intranet/", "http://example.org:8080/x", "https://u:p@example.org/",
        "https://example.org/unsubscribe/42", "https://example.org/a?token=abc", "https://example.org/reset-password/x", "https://example.org/users/sign_in", "https://example.org/logout",
        "https://example.org/d/a8f3k2l9d0s8f7g6h5j4k3l2", "https://x.com/someone/status/1", "file:///etc/passwd", "https://docs.google.com/document/d/abc/edit", "https://example.org/s/abc",
    ]) func leavesKeysButtonsAndThisNetworkAlone(address: String) { #expect(!PageFetcher.mayAsk(for: address)) }

    @Test func asksArXivsHostForPrograms() {
        #expect(PageFetcher.arXivAbstract("https://arxiv.org/pdf/2502.14822v2")?.absoluteString == "https://export.arxiv.org/abs/2502.14822")
        #expect(PageFetcher.arXivAbstract("https://example.org/abs/2502.14822") == nil)
    }

    @Test func aPageThatCantBeAskedForIsPassedOverForGood() async throws {
        let store = try MemexStore(path: ":memory:")
        for (n, address) in ["https://example.org/essay", "https://example.org/a?token=abc", "http://localhost/x"].enumerated() {
            try await store.record(.init(id: Int64(n + 1), address: address, title: "Page \(n)", at: Date(), arrival: .link))
        }
        #expect(try await store.waitingForText(limit: 10).map(\.address) == ["https://example.org/essay"])
        try await store.skipText(page: try await store.waitingForText(limit: 1)[0].id)
        #expect(try await store.waitingForText(limit: 10).isEmpty)
    }

    @Test func aPaperKnownByItsNumberTakesItsTitle() async throws {
        let store = try MemexStore(path: ":memory:"), address = "https://arxiv.org/pdf/2502.14822"
        try await store.record(.init(id: 1, address: address, title: "2502.14822v1", at: Date(), arrival: .link))
        try await store.nameIfNumbered(address, "A Survey of Beaches")
        try await store.nameIfNumbered(address, "Another Name")
        let title = try await store.db.first("SELECT title FROM pages")?.text("title")
        #expect(title == "A Survey of Beaches")
    }
}
