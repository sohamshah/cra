import Testing
@testable import CraCore

@Suite struct BlasHooksTests {
    @Test(arguments: [
        BlasAddress(.today), BlasAddress(.search, query: "a & b=c #1 é?"), BlasAddress(.name, id: 12), BlasAddress(.ask, query: "why + how", pass: "x-1"),
    ]) func anAddressReadsBack(address: BlasAddress) { #expect(BlasAddress(address.url) == address) }

    @Test func othersAreNotItsOwn() {
        #expect(BlasAddress("https://blas.com") == nil)
        #expect(BlasAddress("blasx://today") == nil)
        #expect(BlasAddress("blas://nowhere")?.page == .today)
    }
}
