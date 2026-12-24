import Foundation

/// Whether a profile whose sign-ins are encrypted with a Keychain secret may be opened. Without the secret Chromium drops
/// what it can't decrypt, so the fork asks before it starts Chromium. A copy signed with a certificate of one's own has no
/// team, and the Keychain takes each new build of it for another app: macOS asks for the user's password once a build.
public enum SavedKeyGate: Equatable, Sendable {
    /// The secret was read, or the profile doesn't use one.
    case open
    /// There is a secret, and macOS or the user didn't hand it out: asking again can help.
    case refused
    /// There is none any more (another Mac, a Keychain that was reset): only going on without the sign-ins helps.
    case missing

    /// errSecItemNotFound, which Foundation alone doesn't have.
    private static let notFound: Int32 = -25300

    public init(usesKeychain: Bool, status: Int32, hasSecret: Bool) {
        self = !usesKeychain || (status == 0 && hasSecret) ? .open : status == Self.notFound ? .missing : .refused
    }
}
