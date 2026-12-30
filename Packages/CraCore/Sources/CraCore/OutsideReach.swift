import Foundation

/// Whose words a page's alert, confirm or prompt shows on the iPhone: the frame's that asked, never the address in the
/// address field, which is the page around it or one that is still loading.
public enum MobilePageDialog {
    /// `frameHost`: the frame's own origin, "" when it has none (about:blank, data:).
    public static func title(frameHost: String, isMainFrame: Bool) -> String {
        let site = frameHost.isEmpty ? nil : MobileSettings.siteKey(frameHost)
        if isMainFrame { return site ?? L10n.tr("This page") }
        guard let site else { return L10n.tr("An embedded page") }
        return L10n.tr("An embedded page at \(site)")
    }
}

/// The settings as Export Diagnostics writes them, for a file people attach to public issues: switches, numbers and
/// choices as they are, lists as how many, and anything the person wrote as "set".
public enum DiagnosticsSettings {
    /// Settings whose text is one of a few choices Cra offers.
    public static let choices: Set<String> = [
        "adBlocker", "appLinks", "autoArchive", "calendarMeetingLink", "crashReports", "glassStyle", "language", "littleWindowArchiveAfter",
        "newTabOpens", "nowPlayingStyle", "nowPlayingTint", "readerFont", "readerTheme", "readerWidth", "searchEngine", "selectedTabGlow",
        "sidebarCloseDirection", "sidebarDensity", "sidebarSide", "tabSleepAfter", "websiteAppearance",
    ]

    public static func shared(_ settings: [String: Any]) -> [String: Any] {
        var said: [String: Any] = [:]
        for (key, value) in settings {
            switch value {
            case let list as [Any]: said[key] = list.count
            case let table as [String: Any]: said[key] = table.count
            case let text as String: said[key] = text.isEmpty || (choices.contains(key) && isChoice(text)) ? text : "set"
            default: said[key] = value
            }
        }
        return said
    }

    /// A choice's name as Cra writes it ("twelveHours", "pt-BR").
    private static func isChoice(_ text: String) -> Bool {
        text.count <= 32 && text.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_") }
    }
}

/// The temporary folder a Safari export is unpacked in holds its passwords as plain text. It goes when the import has read
/// it; one that a crash left goes when Cra next starts.
public enum ImportLeftovers {
    private static let prefix = "cra-safari-"

    public static func folderName(pid: Int32) -> String { "\(prefix)\(pid)-\(UUID().uuidString)" }

    /// Whether nothing reads the folder `name` any more: the Cra named in it has ended. Older versions named none, so
    /// theirs go after an hour.
    public static func isLeftOver(_ name: String, modified: Date, now: Date, isRunning: (Int32) -> Bool) -> Bool {
        guard name.hasPrefix(prefix) else { return false }
        let rest = name.dropFirst(prefix.count)
        if UUID(uuidString: String(rest)) != nil { return now.timeIntervalSince(modified) > 3600 }
        guard let separator = rest.firstIndex(of: "-"), let pid = Int32(rest[..<separator]), pid > 0,
              UUID(uuidString: String(rest[rest.index(after: separator)...])) != nil else { return false }
        return !isRunning(pid)
    }
}

/// What an app must be signed with to count as the same maker's. The team a signature names is only text its maker wrote;
/// the one in a certificate that Apple issued isn't.
public enum SigningRequirement {
    public static func text(team: String) -> String? {
        guard team.count == 10, team.unicodeScalars.allSatisfy({ ("A"..."Z").contains($0) || ("0"..."9").contains($0) }) else { return nil }
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }
}

/// The address a tab shows while it goes from one page to another, on Safari's engine (the Mac's tabs, the iPhone's): the
/// old page's until the new one is there, as Chromium does. WebKit names the next page as soon as it is asked for, and a
/// page that sends the tab to a site that never answers would stand under that site's name.
public enum ShownPageAddress {
    /// Whether `address`, which WebKit has just named, is shown now. `committed`: the page in the tab, nil when there is
    /// none yet or this macOS doesn't say.
    public static func showsNow(_ address: String, committed: String?) -> Bool { committed == nil || committed == address }

    /// The address for a page's own menu. `page`: the page in the tab's list of pages.
    public static func whileLoading(_ address: URL?, page: URL?, isLoading: Bool) -> URL? { isLoading ? page ?? address : address }
}
