import Foundation

/// The graph's files within the browser's data folder.
public struct MemexPaths: Sendable, Equatable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }
    public var database: URL { folder.appendingPathComponent("memex.sqlite") }
    public var rules: URL { folder.appendingPathComponent("memex-rules.json") }
    public var commands: URL { folder.appendingPathComponent("memex-commands.json") }
    public var backups: URL { folder.appendingPathComponent("Memex Backups", isDirectory: true) }
}
