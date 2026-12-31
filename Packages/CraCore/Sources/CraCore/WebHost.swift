import Foundation

/// A page's host as Cra names the site: without the "www." in front. Only there: taken out anywhere in the host, one site's
/// name reads as another's in the address field.
public enum WebHost {
    public static func withoutWWW(_ host: String) -> String {
        host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The host of `url` as an address field shows it, in Unicode where that is safe (`IDNDisplay`). Nil without a host.
    public static func shown(for url: String) -> String? {
        guard let host = URL(string: url)?.host, !host.isEmpty else { return nil }
        return withoutWWW(IDNDisplay.host(host))
    }
}
