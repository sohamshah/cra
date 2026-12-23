import Foundation

/// The graph's files within the browser's data folder.
public struct BlasPaths: Sendable, Equatable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }
    public var database: URL { folder.appendingPathComponent("blas.sqlite") }
    public var rules: URL { folder.appendingPathComponent("blas-rules.json") }
    public var commands: URL { folder.appendingPathComponent("blas-commands.json") }
    public var backups: URL { folder.appendingPathComponent("Blas Backups", isDirectory: true) }
}
