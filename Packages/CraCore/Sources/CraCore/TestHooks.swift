import Foundation

/// The ways a test drives Cra from outside (`CRA_COMMAND_FILE`, the `scriptingURLs` default, `agentArguments`). They run scripts in any
/// page and DevTools commands with no question, so they work only in a Cra with a data folder of its own
/// (`CRA_DATA_DIR`), never on the folder that holds a person's tabs and sign-ins.
public enum TestHooks {
    /// Launch arguments of a test copy that let agents in with no question, or let them do more than the user allowed.
    public static let agentArguments: Set<String> = ["mcpApprovesAgents", "mcpAllowsRepl", "mcpAllowsScripts", "mcpAllowsHistory"]

    /// Whether this launch asks for one of them. `arguments`: the names of its `-name value` arguments.
    public static func areAsked(commandFile: String?, scriptingURLs: Bool, arguments: some Sequence<String>) -> Bool {
        commandFile?.isEmpty == false || scriptingURLs || arguments.contains(where: agentArguments.contains)
    }

    /// The environment variables only tests use, by name or by how it starts.
    private static let variables: Set<String> = ["CRA_UPDATE_FEED", "CRA_UPDATE_IDLE_SECONDS", "CRA_SHARING_ENDPOINT", "CRA_LIVE_FOLDER_DEBUG",
                                                 "CRA_AGENT_CONFIG_HOME"]
    private static let variablePrefixes = ["CRA_TEST_", "CRA_SYNC_", "CRA_UBLOCK_", "CRA_STANDARD_", "CRA_INSTANT_LINKS_", "CRA_TIDY_"]
    /// These can only take something away from the Cra they are given to, or keep it off the screen.
    private static let harmless: Set<String> = ["CRA_TEST_BACKGROUND", "CRA_TEST_EVERYDAY_PROFILE", "CRA_TEST_MOCK_KEYCHAIN"]

    /// Which of the variables a launch was given don't count: on the everyday folder, everything that is there for tests.
    public static func variablesLeftOut(_ names: some Sequence<String>, folderIsOwn: Bool) -> [String] {
        guard !folderIsOwn else { return [] }
        return names.filter { name in
            !harmless.contains(name) && (variables.contains(name) || variablePrefixes.contains { name.hasPrefix($0) })
        }.sorted()
    }

    /// `dataFolder` and `chromiumFolder` are what this Cra runs on. Neither may be the everyday folder, be inside it or
    /// hold it, whatever link or upper and lower case names it.
    public static func areAllowed(dataFolder: URL, chromiumFolder: URL, everydayFolder: URL) -> Bool {
        let everyday = parts(everydayFolder)
        return [dataFolder, chromiumFolder].allSatisfy { folder in
            let own = parts(folder)
            return !own.starts(with: everyday) && !everyday.starts(with: own)
        }
    }

    private static func parts(_ folder: URL) -> [String] {
        DataFolderPath.resolvedWhereItExists(folder).pathComponents.map { $0.precomposedStringWithCanonicalMapping.lowercased() }
    }
}

/// What may drive this Cra from outside, decided once as it starts: the test hooks, and the switches the everyday profile
/// refuses (`ChromiumArguments`). A copy of the everyday folder is a folder of its own too, and its cookies and passwords
/// open with Cra's Keychain key. So a folder that opens with that key takes no driver, and a Cra that takes one never uses
/// the key, whatever happens to the folder's marker meanwhile. Headless follows the same two rules (`HeadlessLaunch.refusal`).
public struct OutsideControl: Equatable, Sendable {
    /// `CRA_COMMAND_FILE`, the `scriptingURLs` default and `TestHooks.agentArguments` work.
    public let hooks: Bool
    /// The switches reach Chromium.
    public let switches: Bool
    /// Whether cookies and passwords may be read and written with Cra's Keychain key.
    public var mayUseKeychainKey: Bool { !hooks && !switches }

    /// `wantsHooks` and `wantsSwitches`: what this launch was given. `folderIsOwn`: `TestHooks.areAllowed`.
    /// `opensWithKeychainKey`: the Chromium folder has SafeStorage's marker.
    public init(wantsHooks: Bool, wantsSwitches: Bool, folderIsOwn: Bool, profileIsEveryday: Bool, opensWithKeychainKey: Bool) {
        hooks = wantsHooks && folderIsOwn && !opensWithKeychainKey
        switches = wantsSwitches && !profileIsEveryday && !opensWithKeychainKey
    }
}
