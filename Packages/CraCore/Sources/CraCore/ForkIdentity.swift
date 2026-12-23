import Foundation

/// What this fork goes by. The name and the identifiers are here, in `CRA_BUNDLE_ID` of scripts/memex.sh and in
/// `Command.defaultFolder` (MemexKit); the module stays Cra so upstream's changes keep merging.
public enum ForkIdentity {
    public static let name = "Memex"
    public static let bundleID = "com.sohamshah.memex"
    public static let credit = "Built on Cra, github.com/crabrowser/cra (MIT)."
    /// Under Application Support: its own, so an installed Cra and this never share a profile.
    public static let dataFolder = "Memex"
    public static let keychainService = "com.sohamshah.memex.assistant"
    /// Whether this is the copy that goes by the name. The dev and test copies keep Cra's, which upstream's checks look for.
    public static let isRunning = Bundle.main.bundleIdentifier == bundleID
}
