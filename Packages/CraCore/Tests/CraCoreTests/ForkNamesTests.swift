import Foundation
import Testing
@testable import CraCore

/// What a person or an agent reads in Blas says Blas (ForkIdentity). The second suite needs the look, which
/// scripts/test-fork-names.sh puts on; scripts/fork-names.py reads the code for texts that nothing names.
@Suite struct ForkNamesTests {
    @Test func theCommandAndTheNameChangeAndTheRestStays() {
        func own(_ text: String) -> String { MCPCommandLine.renamed(text, name: "Blas", command: "blas-browser") }
        #expect(own("Usage: cra [--json] doctor --mcp") == "Usage: blas-browser [--json] doctor --mcp")
        #expect(own("Open Cra, or run a normal `cra` / `Cra --mcp` command.") == "Open Blas, or run a normal `blas-browser` / `Cra --mcp` command.")
        #expect(own("cra is Cra --cli (/Applications/Cra.app/Contents/MacOS/Cra --cli)")
            == "blas-browser is Cra --cli (/Applications/Blas.app/Contents/MacOS/Cra --cli)")
        #expect(own("returns cra.page_screenshot() (or CRA_SESSION); how an agent uses cra.") == "returns cra.page_screenshot() (or CRA_SESSION); how an agent uses blas-browser.")
        #expect(own("cra://debug, Craft, ~/.local/bin/cra") == "cra://debug, Craft, ~/.local/bin/cra")
        #expect(own("Cra's own list") == "Blas's own list")
    }

    @Test func theForksCommandReplacesNeitherOfCras() {
        let names = [ForkIdentity.bundleID, "dk.kildahl.cra", "dk.kildahl.cra.dev"].map { MCPCommandLineInstall.commandName(bundleIdentifier: $0) }
        #expect(names == ["blas-browser", "cra", "cra-dev"])
    }

    @Test func settingsSearchLeavesOutRowsTheForkDoesNotHave() {
        let all = SettingsIndex.entries, own = SettingsIndex.own(all), titles = Set(own.map(\.title))
        for gone in ["Updates", "Update channel", "Automatically update Cra", "Send anonymous data to Cra", "Crash reports", "Sync through CloudKit", "Ready-made"] {
            #expect(all.contains { $0.title == gone }, "Settings has no \(gone) row any more")
            #expect(!titles.contains(gone))
        }
        #expect(titles.contains("The blas-browser command") && !titles.contains("The cra command"))
        #expect(titles.contains("Clear browsing data") && titles.contains("Icon"))
    }

    @Test func linksToCrasSiteGoToTheForksOwnPages() {
        #expect(SiteLinks.own("/privacy").hasPrefix("\(ForkIdentity.home)/blob/main/docs/blas.md#"))
        for path in ["/help", "/help/protected-media", "/release-notes", "/go/star", "/move-from-arc", "/anything"] {
            #expect(SiteLinks.own(path).hasPrefix(ForkIdentity.home))
        }
        #expect(HelpMenuLinks.own.compactMap(\.url).allSatisfy { !$0.contains("crabrowser") && !$0.contains("discord") })
    }

    /// White words on a native switch's or button's clay (resources/Blas.xcassets) stay readable in both appearances.
    @Test func theAccentCarriesWhiteWords() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../resources/Blas.xcassets/AccentColor.colorset/Contents.json")
        let set = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let colors = try #require(set["colors"] as? [[String: Any]])
        #expect(colors.count == 2)
        for color in colors {
            let parts = try #require((color["color"] as? [String: Any])?["components"] as? [String: String])
            let channels = try ["red", "green", "blue"].map { name -> Double in
                let written = try #require(parts[name])
                let value = Double(try #require(UInt8(written.dropFirst(2), radix: 16))) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let light = 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
            #expect(1.05 / (light + 0.05) >= 4.5)
        }
    }
}

@Suite(.enabled(if: ForkIdentity.wearsItsLook)) struct ForkNamesInTheLookTests {
    private func cras(_ text: String) -> [String] {
        text.components(separatedBy: "\n").filter {
            $0.range(of: #"(?<![\p{L}/])Cra(?!\p{L}| --)|crabrowser|(?<![\w./~-])cra(?=[\s`,;:)])"#, options: .regularExpression) != nil
        }
    }

    @Test func agentsReadTheForksName() throws {
        #expect(cras(MCPCommandLine.help) == [])
        #expect(cras(MCPCommandLine.skill(command: ForkIdentity.command)) == [])
        #expect(cras(MCPCommandLine.unreachable + MCPAgentLaunch.agentsOffMessage + MCPAgentLaunch.unavailableMessage("")) == [])
        for (repl, only) in [(false, false), (true, false), (true, true)] { #expect(cras(MCPSession.instructions(allowsRepl: repl, replOnly: only)) == []) }
        let tools = try JSONSerialization.data(withJSONObject: MCPProtocol.tools)
        #expect(cras(String(decoding: tools, as: UTF8.self)) == [])
        #expect(MCPCommandLineInstall.scriptState(Data(MCPCommandLineInstall.script(executable: "/a").utf8), executable: "/a") == .current)
        #expect(MCPAgents.displayName(MCPCommandLine.clientName) == "Blas CLI")
    }

    @Test func menusFilesAndLinksSayTheForksName() {
        #expect(!AppMenu.sections.joined().contains("checkForUpdates"))
        #expect(SettingsTab.sync.title(fullName: "") == "Blas")
        #expect(MemberCard.displayName("") == "Blas Member")
        #expect(ArcDataExport.fileName == "Blas Data Export.md")
        #expect(CraVersion.line(short: "1", build: "2", engine: "") == "Blas 1 (2)")
        #expect(ShareCra.link == ForkIdentity.home)
        #expect(HelpMenuLinks.all == HelpMenuLinks.own)
        #expect(!MemberCard.nouns.contains("Crab"))
    }
}
