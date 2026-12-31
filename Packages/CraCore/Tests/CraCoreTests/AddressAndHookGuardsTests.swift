import Foundation
import Testing
@testable import CraCore

struct AddressAndHookGuardsTests {
    @Test(arguments: [
        "https://raw.githubusercontent.com/uBlockOrigin/uAssets/master/filters/filters.txt",
        "https://raw.githubusercontent.com/uBlockOrigin/uAssetsCDN/main/filters/filters.min.txt",
        "https://cdn.jsdelivr.net/gh/uBlockOrigin/uAssets@master/filters/filters.txt",
        "https://cdn.jsdelivr.net/gh/uBlockOrigin/uAssetsCDN@main/filters/filters.min.txt",
        "https://cdn.jsdelivr.net/gh/uBlockOrigin/uAssets/filters/filters.txt",
    ])
    func uBlocksOwnListsAreTrusted(address: String) {
        #expect(Scriptlets.isTrusted(source: address))
    }

    @Test(arguments: [
        "https://raw.githubusercontent.com/someone/lists/main/ublockorigin/uassets/filters.txt",
        "https://raw.githubusercontent.com/someone/ublockorigin/uassets/filters.txt",
        "https://raw.githubusercontent.com/uBlockOrigin/uAssets-copy/main/filters.txt",
        "https://raw.githubusercontent.com/uBlockOrigin/uAssets/../../someone/lists/main/filters.txt",
        "https://raw.githubusercontent.com/uBlockOrigin/uAssets/%2e%2e/%2e%2e/someone/lists/main/filters.txt",
        "https://raw.githubusercontent.com/uBlockOrigin/uAssets%2f..%2f..%2fsomeone/lists/main/filters.txt",
        "https://cdn.jsdelivr.net/gh/someone/lists@main/ublockorigin/uassets/filters.txt",
        "https://cdn.jsdelivr.net/npm/ublockorigin/uassets/filters.txt",
        "https://cdn.jsdelivr.net/gh/uBlockOrigin/uAssets-copy@main/filters.txt",
        "https://ublockorigin.github.io/uAssets/../someone/filters.txt",
    ])
    func aPathThatOnlyNamesUBlockIsNotTrusted(address: String) {
        #expect(!Scriptlets.isTrusted(source: address))
    }

    @Test(arguments: ["javascript:alert(1)", "JavaScript:alert(1)", "  javascript:alert(1)", "java\nscript:alert(1)", "\u{1}javascript:alert(1)",
                      "java\tscript:alert(1)", "view-source:javascript:alert(1)"])
    func aScriptAddressNeedsTheDeveloperSwitch(address: String) {
        #expect(!AppleScriptAddress.isAllowed(address, allowsJavaScript: false))
        #expect(AppleScriptAddress.isAllowed(address, allowsJavaScript: true))
    }

    @Test(arguments: ["", "https://example.com/?q=javascript:x", "http://localhost:3000", "example.com", "about:blank", "file:///tmp/a.html",
                      "chrome://settings", "mailto:a@example.com"])
    func everyOtherAddressOpensAsBefore(address: String) {
        #expect(AppleScriptAddress.isAllowed(address, allowsJavaScript: false))
    }

    @Test func testHooksWorkOnlyOnAFolderOfTheirOwn() {
        let everyday = URL(fileURLWithPath: "/Users/me/Library/Application Support/Cra", isDirectory: true)
        let own = URL(fileURLWithPath: "/tmp/cra-test", isDirectory: true)
        #expect(!TestHooks.areAllowed(dataFolder: everyday, chromiumFolder: everyday.appendingPathComponent("Chromium"), everydayFolder: everyday))
        #expect(TestHooks.areAllowed(dataFolder: own, chromiumFolder: own.appendingPathComponent("Chromium"), everydayFolder: everyday))
        // The everyday pages behind a folder of its own (--user-data-dir), and folders inside or around the everyday one.
        #expect(!TestHooks.areAllowed(dataFolder: own, chromiumFolder: everyday.appendingPathComponent("Chromium"), everydayFolder: everyday))
        #expect(!TestHooks.areAllowed(dataFolder: everyday.appendingPathComponent("Chromium"), chromiumFolder: own, everydayFolder: everyday))
        #expect(!TestHooks.areAllowed(dataFolder: everyday.deletingLastPathComponent(), chromiumFolder: own, everydayFolder: everyday))
        // macOS's disk doesn't tell upper case from lower.
        #expect(!TestHooks.areAllowed(dataFolder: URL(fileURLWithPath: "/users/me/library/application support/CRA"), chromiumFolder: own,
                                      everydayFolder: everyday))
    }

    @Test func aLinkToTheEverydayFolderIsTheEverydayFolder() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let everyday = base.appendingPathComponent("Cra", isDirectory: true), link = base.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createDirectory(at: everyday, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: everyday)
        defer { try? FileManager.default.removeItem(at: base) }
        #expect(!TestHooks.areAllowed(dataFolder: link, chromiumFolder: link.appendingPathComponent("Chromium"), everydayFolder: everyday))
    }

    @Test func aLiveFolderPluginSeesOnlyItsOwnSites() throws {
        let origins = [try LiveFolderSessionOrigin("https://github.com")]
        let own = "https://github.com/a/b/pull/1", other = "https://bank.example/account?id=7"
        #expect(LiveFolderSessionOrigin.visible(own, to: origins) == own)
        #expect(LiveFolderSessionOrigin.visible(other, to: origins) == "")
        #expect(LiveFolderSessionOrigin.visible(nil, to: origins) == "")
        #expect(LiveFolderSessionOrigin.visible("https://github.com.evil.example/", to: origins) == "")
    }

    /// Chrome takes neither on a person's own profile: an extension from the command line, or pages with no origin checks.
    @Test(arguments: ["--load-extension=/tmp/x", "-load-extension=/tmp/x", "--disable-extensions-except=/tmp/x", "--disable-web-security"])
    func theEverydayProfileTakesNoSwitchThatOpensItsPages(given: String) {
        let everyday = ChromiumArguments.forChromium(["/Cra", given, "--lang=da"], everydayProfile: true)
        #expect(everyday.kept == ["/Cra", "--lang=da"] && everyday.leftOut == [given])
        let own = ChromiumArguments.forChromium(["/Cra", given], everydayProfile: false)
        #expect(own.kept == ["/Cra", given] && own.leftOut.isEmpty)
    }

    @Test func anExtensionsNameIsOneFolder() {
        for name in ["", ".", "..", "../Default", "a/b", "/etc", "a\u{0}b", ".hidden", "a/.."] { #expect(!ExtensionFiles.isFolderName(name), "\(name)") }
        for name in ["cjpalhdlnbpafiamejdnhcphjbkeiagm", "My Extension 1.2", "en_US", "pt-BR"] { #expect(ExtensionFiles.isFolderName(name), "\(name)") }
    }

    @Test func anExtensionsFilesStayInItsFolder() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = base.appendingPathComponent("ext", isDirectory: true)
        try fm.createDirectory(at: folder.appendingPathComponent("icons"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        try Data("in".utf8).write(to: folder.appendingPathComponent("icons/a.png"))
        try Data("out".utf8).write(to: base.appendingPathComponent("secret.png"))
        try fm.createSymbolicLink(at: folder.appendingPathComponent("link.png"), withDestinationURL: base.appendingPathComponent("secret.png"))
        for path in ["icons/a.png", "/icons/a.png", "./icons/a.png", "icons/../icons/a.png"] {
            let found = try #require(ExtensionFiles.file(path, in: folder), "\(path)")
            #expect(try String(contentsOf: found, encoding: .utf8) == "in")
        }
        for path in ["../secret.png", "icons/../../secret.png", "link.png", "", "missing.png"] {
            #expect(ExtensionFiles.file(path, in: folder) == nil, "\(path)")
        }
        // An unpacked extension is a link to its own folder.
        let link = base.appendingPathComponent("linked", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: folder)
        #expect(ExtensionFiles.file("icons/a.png", in: link) != nil)
    }

    @Test func onlyCrasOwnUpdateRunsAhead() {
        #expect(UpdatePrewarm.mayRun(signatureValid: true, team: "A", ownTeam: "A"))
        #expect(!UpdatePrewarm.mayRun(signatureValid: false, team: "A", ownTeam: "A"))
        #expect(!UpdatePrewarm.mayRun(signatureValid: true, team: "B", ownTeam: "A"))
        #expect(!UpdatePrewarm.mayRun(signatureValid: true, team: nil, ownTeam: "A"))
        // A build without a team (a developer's own) has none to compare.
        #expect(UpdatePrewarm.mayRun(signatureValid: true, team: nil, ownTeam: nil))
        #expect(!UpdatePrewarm.mayRun(signatureValid: false, team: nil, ownTeam: nil))
    }

    @Test func anUpdateRunsOnlyFromSparklesFolder() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let staged = base.appendingPathComponent("Installation", isDirectory: true), other = base.appendingPathComponent("Other.app", isDirectory: true)
        try fm.createDirectory(at: staged.appendingPathComponent("x/Cra.app"), withIntermediateDirectories: true)
        try fm.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        try fm.createSymbolicLink(at: staged.appendingPathComponent("Linked.app"), withDestinationURL: other)
        #expect(UpdatePrewarm.isWithin(staged.appendingPathComponent("x/Cra.app"), staged))
        #expect(!UpdatePrewarm.isWithin(staged.appendingPathComponent("Linked.app"), staged))
        #expect(!UpdatePrewarm.isWithin(other, staged))
        #expect(!UpdatePrewarm.isWithin(staged, staged))
    }

    @Test func downloadHistoryLeavesWithTheDialog() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func entry(_ name: String, _ age: TimeInterval, _ profile: String?) -> DownloadList.Entry {
            .init(id: UUID(), path: "/d/\(name)", date: now.addingTimeInterval(-age), profile: profile)
        }
        let entries = [entry("new", 60, "Default"), entry("old", 90_000, "Default"), entry("work", 60, "Profile 2"), entry("before profiles", 60, nil)]
        let hour = #"[["browser.clear_data.download_history"],0]"#, all = #"[["browser.clear_data.download_history"],4]"#
        let range = try #require(BrowsingDataClear.downloadsRange(messageJSON: hour, now: now))
        #expect(DownloadList.kept(entries, clearing: range, profile: "Default").map(\.name) == ["old", "work"])
        let allTime = try #require(BrowsingDataClear.downloadsRange(messageJSON: all, now: now))
        #expect(DownloadList.kept(entries, clearing: allTime, profile: "Default").map(\.name) == ["work"])
        #expect(BrowsingDataClear.downloadsRange(messageJSON: #"[["browser.clear_data.browsing_history"],4]"#, now: now) == nil)
    }
}

/// An address field names the site whose page is shown: only a "www." in front of the host may be left out. Taken out anywhere
/// in it, one site's host reads as another's.
struct ShownHostTests {
    private static let lookalikes = [("https://awww.pple.com/login", "awww.pple.com"), ("https://paypal.www.com/", "paypal.www.com"),
                                     ("https://paypal.cwww.om/", "paypal.cwww.om"), ("https://www.awww.pple.com/", "awww.pple.com")]

    @Test(arguments: lookalikes) func aSiteNeverReadsAsAnother(url: String, shown: String) {
        #expect(AppSettings.siteKey(for: url) == shown)
        #expect(WebHost.shown(for: url) == shown)
        let tab = TabData(url: url, title: "")
        #expect(tab.sidebarSubtitle(developerMode: true) == shown)
    }

    @Test func aLeadingWWWIsStillLeftOut() {
        #expect(WebHost.shown(for: "https://www.example.com/a") == "example.com")
        #expect(AppSettings.siteKey(for: "https://WWW.Example.com/a") == "example.com")
        #expect(WebHost.shown(for: "https://www.xn--90afbaegsvtbbvj3lm.xn--p1ai/") == "мысдобройодежды.рф")
        #expect(WebHost.shown(for: "about:blank") == nil)
        #expect(WebHost.shown(for: "") == nil)
    }
}

/// A program on the Mac can copy the everyday data folder and start Cra on the copy: a folder "of its own", but one that opens
/// with Cra's Keychain key. So a Cra something outside may drive never uses that key, and a folder that needs it takes no driver.
struct OutsideControlTests {
    private func control(hooks: Bool = false, switches: Bool = false, own: Bool = true, everyday: Bool = false, keychain: Bool = false) -> OutsideControl {
        OutsideControl(wantsHooks: hooks, wantsSwitches: switches, folderIsOwn: own, profileIsEveryday: everyday, opensWithKeychainKey: keychain)
    }

    /// Launch arguments that let agents in without asking, or let them do more, drive Cra as much as a command file does.
    @Test(arguments: ["mcpApprovesAgents", "mcpAllowsRepl", "mcpAllowsScripts", "mcpAllowsHistory"])
    func anArgumentThatLetsAgentsInIsAHook(argument: String) {
        #expect(TestHooks.areAsked(commandFile: nil, scriptingURLs: false, arguments: [argument, "AppleLanguages"]))
    }

    @Test func ordinaryArgumentsAreNoHook() {
        #expect(!TestHooks.areAsked(commandFile: nil, scriptingURLs: false, arguments: ["AppleLanguages", "NSDocumentRevisionsDebugMode", "mcpEnabled"]))
        #expect(!TestHooks.areAsked(commandFile: "", scriptingURLs: false, arguments: []))
        #expect(TestHooks.areAsked(commandFile: "/tmp/commands", scriptingURLs: false, arguments: []))
        #expect(TestHooks.areAsked(commandFile: nil, scriptingURLs: true, arguments: []))
    }

    @Test func anOrdinaryLaunchTakesNoDriverAndKeepsItsKey() {
        for keychain in [true, false] {
            let launch = control(own: false, everyday: true, keychain: keychain)
            #expect(!launch.hooks && !launch.switches && launch.mayUseKeychainKey)
            #expect(control(keychain: keychain).mayUseKeychainKey)
        }
    }

    @Test func aFolderOfItsOwnTakesTheDriverButNeverTheKey() {
        let hooks = control(hooks: true), switches = control(switches: true)
        #expect(hooks.hooks && !hooks.switches && !hooks.mayUseKeychainKey)
        #expect(switches.switches && !switches.hooks && !switches.mayUseKeychainKey)
    }

    @Test func aCopyOfTheEverydayFolderTakesNoDriver() {
        let copy = control(hooks: true, switches: true, keychain: true)
        #expect(!copy.hooks && !copy.switches && copy.mayUseKeychainKey)
    }

    @Test func theEverydayFolderTakesNoDriver() {
        let everyday = control(hooks: true, switches: true, own: false, everyday: true, keychain: true)
        #expect(!everyday.hooks && !everyday.switches && everyday.mayUseKeychainKey)
        // The marker is gone, or was never there: the folder still counts.
        let unmarked = control(hooks: true, switches: true, own: false, everyday: true)
        #expect(!unmarked.hooks && !unmarked.switches && unmarked.mayUseKeychainKey)
    }

    @Test(arguments: ["--remote-debugging-port=0", "--remote-debugging-pipe", "--load-extension=/tmp/x", "--disable-extensions-except=/tmp/x",
                      "--disable-web-security"])
    func everySwitchTheEverydayProfileRefusesAsksForControl(given: String) {
        #expect(ChromiumArguments.asksForControl(["/Cra", given]))
    }

    @Test func otherArgumentsDont() {
        #expect(!ChromiumArguments.asksForControl(["/Cra", "--user-data-dir=/tmp/x", "https://a.example", "--", "--remote-debugging-port=0"]))
    }

    /// A first launch: the folder Chromium will make isn't there yet, and one of the two paths goes through a link.
    @Test func theEverydayProfileCountsBeforeItExists() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let disk = base.appendingPathComponent("disk", isDirectory: true), link = base.appendingPathComponent("link", isDirectory: true)
        try fm.createDirectory(at: disk.appendingPathComponent("Cra"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: disk)
        defer { try? fm.removeItem(at: base) }
        #expect(HeadlessLaunch.isEverydayProfile(chromiumFolder: disk.appendingPathComponent("Cra/Chromium"), defaultFolder: link.appendingPathComponent("Cra")))
        #expect(HeadlessLaunch.isEverydayProfile(chromiumFolder: link.appendingPathComponent("Cra/Chromium"), defaultFolder: disk.appendingPathComponent("Cra")))
        #expect(!HeadlessLaunch.isEverydayProfile(chromiumFolder: disk.appendingPathComponent("Other/Chromium"), defaultFolder: link.appendingPathComponent("Cra")))
    }
}
