import Foundation
import BlasKit
import Observation

/// What the user chose for Blas (`blas-settings.json` in the data folder). The API key is in the Keychain, not here.
struct BlasSettings: Codable, Equatable {
    enum Provider: String, Codable, CaseIterable, Identifiable {
        case claudeCode, claudeAPI, onDevice, chatServer
        var id: String { rawValue }
        var name: String {
            switch self {
            case .claudeCode: "Claude Code (your plan)"
            case .claudeAPI: "Claude API (your key)"
            case .onDevice: "On this Mac (Apple)"
            case .chatServer: "Ollama or another server"
            }
        }
        /// Whether what is asked leaves the Mac.
        var leavesThisMac: Bool { self == .claudeCode || self == .claudeAPI }
    }

    var recording = true
    var provider: Provider?
    var claudeCodeModel = ""
    var claudeAPIModel = ClaudeAPIProvider.defaultModel
    var effort = "medium"
    var serverAddress = "http://localhost:11434/v1"
    var serverModel = ""
    /// Reads pages with the on-device model while the Mac is idle: summaries, people, topics and how they are joined.
    var digests = true
    /// Writes yesterday's journal entry each morning, with the on-device model.
    var journal = true
    var suggestsInCommandBar = true
    /// Asks sites again for pages brought in with only their titles (PageFetcher). It goes to the network, so it is asked for.
    var fillsIn = false
    var backups = true
    /// On the pages themselves: what was saved from them is marked, a long one offers the place where reading stopped, and
    /// one that doesn't come offers its kept text.
    var marksPages = true
    var offersPlace = true
    var helpsWhenGone = true
    var exportFolder = ""

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self), standard = BlasSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
        // A file that can't say whether to record must not turn recording on by itself.
        recording = try c.decodeIfPresent(Bool.self, forKey: .recording) ?? true
        provider = value(.provider, standard.provider)
        claudeCodeModel = value(.claudeCodeModel, standard.claudeCodeModel)
        claudeAPIModel = value(.claudeAPIModel, standard.claudeAPIModel)
        effort = value(.effort, standard.effort)
        serverAddress = value(.serverAddress, standard.serverAddress)
        serverModel = value(.serverModel, standard.serverModel)
        digests = value(.digests, standard.digests)
        journal = value(.journal, standard.journal)
        suggestsInCommandBar = value(.suggestsInCommandBar, standard.suggestsInCommandBar)
        fillsIn = value(.fillsIn, standard.fillsIn)
        backups = value(.backups, standard.backups)
        marksPages = value(.marksPages, standard.marksPages)
        offersPlace = value(.offersPlace, standard.offersPlace)
        helpsWhenGone = value(.helpsWhenGone, standard.helpsWhenGone)
        exportFolder = value(.exportFolder, standard.exportFolder)
    }
}

/// The one secret Blas keeps, typed by the user in its settings.
enum BlasKey {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: ForkIdentity.keychainService, kSecAttrAccount: "anthropic-api-key"]
    }
    static var saved: String? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { a, _ in a } as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
    @discardableResult static func save(_ key: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return true }
        return SecItemAdd(query.merging([kSecValueData: Data(key.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { a, _ in a } as CFDictionary, nil) == errSecSuccess
    }
}
