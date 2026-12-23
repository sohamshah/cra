import Testing
@testable import CraCore

@Suite struct MemexHooksTests {
    @Test(arguments: [
        MemexAddress(.today), MemexAddress(.search, query: "a & b=c #1 é?"), MemexAddress(.name, id: 12), MemexAddress(.ask, query: "why + how", pass: "x-1"),
    ]) func anAddressReadsBack(address: MemexAddress) { #expect(MemexAddress(address.url) == address) }

    @Test func othersAreNotItsOwn() {
        #expect(MemexAddress("https://memex.com") == nil)
        #expect(MemexAddress("memexx://today") == nil)
        #expect(MemexAddress("memex://nowhere")?.page == .today)
    }
}
