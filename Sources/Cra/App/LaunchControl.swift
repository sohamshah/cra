import Foundation

/// `OutsideControl` for this launch. main.swift reads it before anything opens the profile.
enum LaunchControl {
    /// The everyday profile takes none of `ChromiumArguments`' switches. CRA_TEST_EVERYDAY_PROFILE=1 has a scenario's folder
    /// count as that profile; nothing makes the everyday one count as another.
    /// The installed app's folder and a dev build's both do, whichever of the two this Cra is.
    static let profileIsEveryday = AppPaths.everydayFolders.contains { HeadlessLaunch.isEverydayProfile(chromiumFolder: AppPaths.chromiumCache, defaultFolder: $0) }
        || environment("CRA_TEST_EVERYDAY_PROFILE") == "1"

    static let current = OutsideControl(
        wantsHooks: TestHooks.areAsked(commandFile: environment("CRA_COMMAND_FILE"), scriptingURLs: UserDefaults.standard.bool(forKey: "scriptingURLs"),
                                       arguments: UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain).keys),
        wantsSwitches: ChromiumArguments.asksForControl(ProcessInfo.processInfo.arguments),
        folderIsOwn: AppPaths.allowsTestHooks,
        profileIsEveryday: profileIsEveryday,
        opensWithKeychainKey: FileManager.default.fileExists(atPath: AppPaths.chromiumCache.appendingPathComponent(SafeStorage.markerName).path))

    /// CRA_TEST_MOCK_KEYCHAIN=1 keeps a test away from the Mac's Keychain; it can only take the key away.
    static let mayUseKeychainKey = current.mayUseKeychainKey && environment("CRA_TEST_MOCK_KEYCHAIN") != "1"

    private static func environment(_ name: String) -> String? {
        ProcessInfo.processInfo.environment[name].flatMap { $0.isEmpty ? nil : $0 }
    }
}
