import CraCore
import Testing

@Suite struct SavedKeyGateTests {
    @Test func onlyAProfileWhoseSecretCanBeReadOpens() {
        #expect(SavedKeyGate(usesKeychain: false, status: -25300, hasSecret: false) == .open)
        #expect(SavedKeyGate(usesKeychain: true, status: 0, hasSecret: true) == .open)
        // Denied, cancelled, a locked Keychain, or an answer that is no text.
        for status: Int32 in [-25293, -128, -25308, 0] { #expect(SavedKeyGate(usesKeychain: true, status: status, hasSecret: false) == .refused) }
        #expect(SavedKeyGate(usesKeychain: true, status: -25300, hasSecret: false) == .missing)
    }
}
