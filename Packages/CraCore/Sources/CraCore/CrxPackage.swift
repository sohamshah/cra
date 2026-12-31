/// A file picked in Settings ▸ Extensions ▸ Install from .crx File… (#1065): what its header says it is, before Cra hands
/// it to Chrome's own installer (which checks the signature). A .crx starts with "Cr24" and a little-endian format version;
/// Chrome installs only version 3 (CRX3) and says "CRX_HEADER_INVALID" for the older version 2.
public enum CrxPackage {
    public enum Check: Equatable, Sendable {
        case crx3
        case olderFormat(version: UInt32)
        case notAPackage
    }

    /// For chrome://extensions, around a package let go on it: Chrome takes one in Developer mode only. The page keeps whether
    /// the mode was off, and it goes off again then; it stayed on, and Chrome checks an unpacked extension less with it.
    public static let developerModeOn = """
    chrome.developerPrivate.getProfileConfiguration().then(p => { window.craModeWasOff ??= !p.inDeveloperMode; \
    if (!p.inDeveloperMode) chrome.developerPrivate.updateProfileConfiguration({inDeveloperMode: true}); })
    """
    public static let developerModeBack = """
    if (window.craModeWasOff) chrome.developerPrivate.updateProfileConfiguration({inDeveloperMode: false}); delete window.craModeWasOff
    """

    public static func check(header: [UInt8]) -> Check {
        guard header.count >= 8, Array(header[0..<4]) == Array("Cr24".utf8) else { return .notAPackage }
        let version = UInt32(header[4]) | UInt32(header[5]) << 8 | UInt32(header[6]) << 16 | UInt32(header[7]) << 24
        return version == 3 ? .crx3 : .olderFormat(version: version)
    }

    /// What Settings says instead of installing; nil for a package Chrome can take.
    public static func message(_ check: Check) -> String? {
        switch check {
        case .crx3: return nil
        case .olderFormat(let v):
            return L10n.tr("This .crx is in an older format (version \(v)) that Chrome no longer installs. Get a current build of the extension.")
        case .notAPackage: return L10n.tr("That file isn't a Chrome extension package (.crx).")
        }
    }
}
