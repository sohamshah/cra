import Foundation

/// The addresses a script may give a tab (`set URL of tab …`, `make new tab with properties {URL:…}`). A `javascript:`
/// address runs in the page the tab shows, signed in as the person, so it needs what `execute … javascript` needs:
/// View ▸ Developer ▸ Allow JavaScript from Apple Events.
public enum AppleScriptAddress {
    public static func isAllowed(_ address: String, allowsJavaScript: Bool) -> Bool {
        allowsJavaScript || !runsScript(address)
    }

    /// Read as a browser reads an address: spaces and control characters before it, and tabs and line breaks anywhere
    /// in it, don't count.
    static func runsScript(_ address: String) -> Bool {
        let read = String(String.UnicodeScalarView(address.unicodeScalars.filter { $0.value > 0x20 && $0.value != 0x7F })).lowercased()
        var rest = Substring(read)
        while rest.hasPrefix("view-source:") { rest = rest.dropFirst("view-source:".count) }
        return rest.hasPrefix("javascript:")
    }
}
