import Foundation

/// What this fork goes by. The name and the identifiers are here, in `CRA_BUNDLE_ID` of scripts/blas.sh and in
/// `Command.defaultFolder` (BlasKit); the module stays Cra so upstream's changes keep merging.
public enum ForkIdentity {
    public static let name = "Blas"
    /// What its record of visited pages is called, in its tab and its menus.
    public static let memory = "Memory"
    /// Its own icon's name in Settings ▸ Icon.
    public static let iconName = "Fossil"
    /// The symbol name its mark goes by where a row takes a symbol: a suggestion from memory, a command.
    public static let symbol = "blas.fossil"
    public static let bundleID = "com.blaslabs.blas"
    public static let credit = "Built on Cra, github.com/crabrowser/cra (MIT)."
    /// Under Application Support: its own, so an installed Cra and this never share a profile.
    public static let dataFolder = "Blas"
    public static let keychainService = "com.blaslabs.blas.assistant"
    /// Whether this is the copy that goes by the name. The dev and test copies keep Cra's, which upstream's checks look for.
    public static let isRunning = Bundle.main.bundleIdentifier == bundleID
    /// Whether the app wears this fork's mark, type and colours outside the memory's own pages. A test copy does when it is
    /// asked to (blas-look.scenario), so the look can be checked without building the whole app under its name.
    public static let wearsItsLook = isRunning || ProcessInfo.processInfo.environment["CRA_BLAS_LOOK"] == "1"

    /// What this copy calls itself: the fork's name, or Cra where the look isn't worn.
    public static let appName = wearsItsLook ? name : "Cra"
    /// `text` with this copy's name for each "Cra" in it: for what a person sees and no `L10n` call gives (a file's name, a line
    /// put on the pasteboard). `L10n` does the same for every text of its own.
    public static func named(_ text: String) -> String { wearsItsLook ? L10nCatalog.named(text, name) : text }
    /// Where this fork lives: its source, its issues and its releases.
    public static let home = "https://github.com/sohamshah/cra"
}
