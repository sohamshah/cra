import Foundation

/// The files an extension's manifest and settings name. Both come from outside Cra (another browser's folder, a
/// downloaded extension), so a name may not lead anywhere but the extension's own folder.
public enum ExtensionFiles {
    /// Whether `name` (an extension's ID, a locale) is one visible folder, safe to add to a path.
    public static func isFolderName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
    }

    /// The file at `path` in the extension's `folder`, or nil when there is none or it is outside, also through a link
    /// (Chrome doesn't follow one out of the extension either). `folder` may itself be a link, as an unpacked one is.
    public static func file(_ path: String, in folder: URL) -> URL? {
        guard !path.isEmpty, !path.contains("\0") else { return nil }
        let root = DataFolderPath.resolved(folder).pathComponents
        let file = DataFolderPath.resolved(folder.appendingPathComponent(path))
        let parts = file.pathComponents
        guard parts.count > root.count, parts.starts(with: root), FileManager.default.fileExists(atPath: file.path) else { return nil }
        return URL(fileURLWithPath: file.path, isDirectory: false)
    }
}
