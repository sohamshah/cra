// swift-tools-version:5.10
import PackageDescription

// Memex's knowledge graph: every page visited, what it said and how pages connect. No AppKit and no engine, so
// `swift test --package-path Packages/MemexKit` runs on its own, and the `memex` command reads the same database the
// browser writes.
let package = Package(
    name: "MemexKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MemexKit", targets: ["MemexKit"]),
        .library(name: "MemexCommand", targets: ["MemexCommand"]),
    ],
    targets: [
        .target(name: "MemexKit", swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))],
                linkerSettings: [.linkedLibrary("sqlite3"), .linkedFramework("Accelerate"), .linkedFramework("NaturalLanguage")]),
        .target(name: "MemexCommand", dependencies: ["MemexKit"]),
        .executableTarget(name: "memex", dependencies: ["MemexCommand"]),
        .testTarget(name: "MemexKitTests", dependencies: ["MemexKit", "MemexCommand"]),
    ],
    swiftLanguageVersions: [.v5]
)
