import Foundation
import Testing
@testable import CraCore

/// What a page, a file on the Mac or another program can reach, decided in one place each.
@Suite struct PageDialogNameTests {
    @Test func aDialogNamesTheFrameThatAsked() {
        #expect(MobilePageDialog.title(frameHost: "www.example.com", isMainFrame: true) == "example.com")
        #expect(MobilePageDialog.title(frameHost: "ads.example", isMainFrame: false) == "An embedded page at ads.example")
    }

    @Test func aFrameWithNoSiteOfItsOwnIsNeverNamedAfterThePageAroundIt() {
        #expect(MobilePageDialog.title(frameHost: "", isMainFrame: true) == "This page")
        #expect(MobilePageDialog.title(frameHost: "", isMainFrame: false) == "An embedded page")
    }
}

@Suite struct CertificateExceptionTests {
    private let first = Data([1]), second = Data([2])

    @Test func goingOnTrustsTheCertificateTheWarningWasAboutOnly() {
        var exceptions = MobileCertificateExceptions()
        exceptions.note(certificate: first, host: "Router.example")
        exceptions.allow("router.example", certificate: exceptions.lastSeen("router.example"))
        #expect(exceptions.allows("router.example", certificate: first))
        #expect(!exceptions.allows("router.example", certificate: second), "another certificate gets the warning again")
        #expect(!exceptions.allows("other.example", certificate: first))
    }

    @Test func aCertificateThatCannotBeReadIsNotTheOneAllowed() {
        var exceptions = MobileCertificateExceptions()
        exceptions.allow("router.example", certificate: first)
        #expect(!exceptions.allows("router.example"))
    }
}

@Suite struct SearchSuggestionRequestTests {
    @Test func incognitoTypingIsNotSentToTheSearchEngine() {
        #expect(SearchSuggestionRequest.query("cra browser", enabled: true, incognito: true) == nil)
        #expect(SearchSuggestionRequest.query(" cra browser ", enabled: true, incognito: false) == "cra browser")
    }

    @Test func nothingIsAskedWithSuggestionsOffOrForAnAddress() {
        #expect(SearchSuggestionRequest.query("cra", enabled: false, incognito: false) == nil)
        #expect(SearchSuggestionRequest.query("  ", enabled: true, incognito: false) == nil)
        #expect(SearchSuggestionRequest.query("https://example.com", enabled: true, incognito: false) == nil)
    }
}

@Suite struct DiagnosticsSettingsTests {
    private func shared(_ settings: AppSettings) throws -> [String: Any] {
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any])
        return DiagnosticsSettings.shared(json)
    }

    @Test func whatThePersonWroteOrListedIsCountedNotNamed() throws {
        var settings = AppSettings()
        settings.memberName = "Secretname"
        settings.homeHiddenSites = ["secret-home.example"]
        settings.pausedFilterHosts = ["secret-paused.example"]
        settings.customBlocklists = ["https://secret-list.example/list.txt"]
        settings.personalBlockFilters = "secret-filter.example##.ad"
        settings.commandBarExcludedSites = ["secret-bar.example"]
        settings.siteSearchAddresses = ["secret-key": "https://secret-search.example/?q=%s"]
        settings.newTabPageAddress = "https://secret-tab.example"
        settings.developerHosts = ["secret-dev.example"]
        let said = try shared(settings)
        let text = String(decoding: try JSONSerialization.data(withJSONObject: said, options: [.withoutEscapingSlashes]), as: UTF8.self)
        #expect(!text.lowercased().contains("secret"), "\(text)")
        #expect(said["homeHiddenSites"] as? Int == 1)
        #expect(said["memberName"] as? String == "set")
        #expect(said["siteSearchAddresses"] as? Int == 1)
    }

    @Test func switchesNumbersAndChoicesStay() throws {
        let said = try shared(AppSettings())
        #expect(said["searchSuggestions"] as? Bool == true)
        #expect(said["adBlocker"] as? String == "cra")
        #expect(said["glassStyle"] as? String == "tinted")
        #expect(said["newTabPageAddress"] as? String == "")
    }

    /// A new setting that holds text is left out of an export until someone says it is one of a few choices.
    @Test func everyChoiceIsListed() throws {
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings())) as? [String: Any])
        let texts = Set(json.filter { $0.value is String }.keys)
        #expect(texts.subtracting(DiagnosticsSettings.choices) == ["newTabPageAddress"])
    }

    @Test func textInAPlaceForAChoiceIsNotShown() {
        #expect(DiagnosticsSettings.shared(["adBlocker": "https://secret.example"])["adBlocker"] as? String == "set")
    }
}

@Suite struct ImportLeftoversTests {
    @Test func aFolderAnEndedCraLeftGoes() {
        let now = Date()
        func isLeft(_ name: String, running: Set<Int32> = [], age: TimeInterval = 5) -> Bool {
            ImportLeftovers.isLeftOver(name, modified: now.addingTimeInterval(-age), now: now, isRunning: running.contains)
        }
        let own = ImportLeftovers.folderName(pid: 412)
        #expect(own.hasPrefix("cra-safari-412-"))
        #expect(isLeft(own), "the Cra that unpacked it has quit or crashed")
        #expect(!isLeft(own, running: [412]), "another Cra is reading it")
        #expect(!isLeft("cra-safari-" + UUID().uuidString), "an older Cra's name says no process: it may be in use")
        #expect(isLeft("cra-safari-" + UUID().uuidString, age: 7200))
        #expect(!isLeft("something-else", age: 7200))
        #expect(!isLeft("cra-safari-123-personal", age: 7200))
    }
}

@Suite struct TestVariableTests {
    @Test func theEverydayFolderTakesNoTestVariables() {
        let given = ["CRA_UPDATE_FEED", "CRA_UBLOCK_PACKAGE", "CRA_SHARING_ENDPOINT", "CRA_LIVE_FOLDER_DEBUG", "CRA_TEST_SAVE_PAGE_HTML",
                     "CRA_SYNC_ICLOUD_DIR", "CRA_STANDARD_YOUTUBE_LISTS", "CRA_AGENT_CONFIG_HOME"]
        #expect(TestHooks.variablesLeftOut(given, folderIsOwn: false) == given.sorted())
        #expect(TestHooks.variablesLeftOut(given, folderIsOwn: true).isEmpty)
    }

    /// The ones a person may use on their own Cra, and the ones that only take something away.
    @Test func otherVariablesStay() {
        let kept = ["CRA_DATA_DIR", "CRA_PERF", "CRA_FLAGS", "CRA_HITCH_LOG", "CRA_SESSION", "CRA_NETWORK_FILTER_DIR", "CRA_HEADER_RULES_SOCK",
                    "CRA_TEST_BACKGROUND", "CRA_TEST_EVERYDAY_PROFILE", "CRA_TEST_MOCK_KEYCHAIN", "PATH", "HOME"]
        #expect(TestHooks.variablesLeftOut(kept, folderIsOwn: false).isEmpty)
    }
}

@Suite struct SigningRequirementTests {
    @Test func theTeamIsAskedOfApplesCertificateNotOfWhatTheSignatureSays() {
        #expect(SigningRequirement.text(team: "AB12CD34EF") == "anchor apple generic and certificate leaf[subject.OU] = \"AB12CD34EF\"")
    }

    @Test(arguments: ["", "short", "AB12CD34E\"", "ab12cd34ef", "AB12CD34EFG"])
    func whatIsNoTeamMakesNoRequirement(team: String) {
        #expect(SigningRequirement.text(team: team) == nil)
    }
}

@Suite struct UploadPlacesTests {
    @Test func anOpenFileIsJudgedByWhereItIsNow() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let keys = home.appendingPathComponent(".ssh"), file = home.appendingPathComponent("notes.txt")
        try fm.createDirectory(at: keys, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        try Data([1]).write(to: file)
        let opened = open(file.path, O_RDONLY)
        defer { close(opened) }
        #expect(MCPUploadPlaces.allows(opened: opened, home: home.path, dataFolders: [], exports: []))
        try fm.moveItem(at: file, to: keys.appendingPathComponent("notes.txt"))
        #expect(!MCPUploadPlaces.allows(opened: opened, home: home.path, dataFolders: [], exports: []))
        #expect(!MCPUploadPlaces.allows(opened: -1, home: home.path, dataFolders: [], exports: []))
    }

    @Test func aLinkedExportDirectoryCannotExposeOtherProfileFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let profile = root.appendingPathComponent("Chromium")
        let exports = root.appendingPathComponent("mcp-exports")
        try fm.createDirectory(at: profile, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data([1]).write(to: profile.appendingPathComponent("Cookies"))
        try fm.createSymbolicLink(at: exports, withDestinationURL: profile)
        #expect(!MCPUploadPlaces.allows(exports.appendingPathComponent("Cookies").path, home: root.path,
                                        dataFolders: [root.path], exports: [exports.path]))
    }

    private func allows(_ path: String) -> Bool {
        MCPUploadPlaces.allows(path, home: "/Users/me", dataFolders: ["/Users/me/Library/Application Support/Cra", "/private/tmp/own"],
                               exports: ["/private/tmp/own/mcp-exports"])
    }

    @Test(arguments: ["/Users/me/.ssh/id_ed25519", "/Users/me/.SSH/config", "/Users/me/.gnupg/key", "/Users/me/.aws/credentials",
                      "/Users/me/Library/Keychains/login.keychain-db", "/Users/me/Library/Application Support/Cra/Chromium/Default/Cookies",
                      "/Users/me/Documents/../.ssh/id_rsa", "/private/tmp/own/mcp.json",
                      "/private/tmp/own/mcp-exports/../mcp.json"])
    func keysAndCrasOwnFilesNeverGoToAPage(path: String) {
        #expect(!allows(path))
    }

    @Test(arguments: [".config/gh/hosts.yml", ".config/gcloud/credentials.db", ".azure/msal_token_cache.json", ".kube/config",
                      ".docker/config.json", ".netrc", ".git-credentials", ".npmrc", ".pypirc", ".cargo/credentials.toml", ".pgpass",
                      ".codex/auth.json", ".claude/.credentials.json", ".password-store/bank.gpg", "Library/Cookies/Cookies.binarycookies",
                      "Library/Application Support/Google/Chrome/Default/Login Data", "Library/Application Support/Firefox/Profiles/a/logins.json",
                      "Library/Application Support/Arc/User Data/Default/Cookies", "Library/Safari/History.db",
                      "Library/Application Support/net.imput.helium/Default/Cookies", "Library/Application Support/Yab/Chromium/space-1/Cookies",
                      "Library/Application Support/Fast/Chromium/space-1/Cookies",
                      "Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies"])
    func otherProgramsSignInsNeverGoToAPage(path: String) {
        #expect(!allows("/Users/me/" + path))
        #expect(allows("/Users/me/project/" + path), "only the home folder's own: a project's file of that name is the user's to pass on")
    }

    @Test(arguments: [".config/nvim/init.lua", ".netrc.example", ".claude/skills/notes.md", ".codex/config.toml", ".cargo/bin/tool",
                      "Library/Application Support/Google/DriveFS/a.txt", "Library/Mobile Documents/com~apple~CloudDocs/cv.pdf",
                      "Downloads/Google/Chrome/a.png"])
    func filesBesideThemDo(path: String) { #expect(allows("/Users/me/" + path)) }

    @Test(arguments: ["/Users/me/Documents/report.pdf", "/Users/me/.sshnotes.txt", "/Users/me/project/.env.example", "/private/tmp/ownership.txt",
                      "/private/tmp/own/mcp-exports/page.pdf"])
    func otherFilesDo(path: String) { #expect(allows(path)) }
}

@Suite struct ShownPageAddressTests {
    @Test func theNextAddressWaitsForItsPage() {
        #expect(!ShownPageAddress.showsNow("https://bank.example/", committed: "https://evil.example/"))
        #expect(ShownPageAddress.showsNow("https://evil.example/#more", committed: "https://evil.example/#more"), "a page's own change")
        #expect(ShownPageAddress.showsNow("https://bank.example/", committed: nil), "a new tab has no other page to mix it up with")
        // window.open's empty page is one its opener can write in.
        #expect(!ShownPageAddress.showsNow("https://bank.example/", committed: "about:blank"))
    }

    @Test func aPagesMenuNamesThePageThatIsThere() {
        let page = URL(string: "https://evil.example/"), next = URL(string: "https://bank.example/")
        #expect(ShownPageAddress.whileLoading(next, page: page, isLoading: true) == page)
        #expect(ShownPageAddress.whileLoading(next, page: next, isLoading: false) == next)
        #expect(ShownPageAddress.whileLoading(next, page: nil, isLoading: true) == next)
    }
}
