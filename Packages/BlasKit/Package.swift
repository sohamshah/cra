// swift-tools-version:5.10
import PackageDescription

// Blas's knowledge graph: every page visited, what it said and how pages connect. No AppKit and no engine, so
// `swift test --package-path Packages/BlasKit` runs on its own, and the `blas` command reads the same database the
// browser writes.
let package = Package(
    name: "BlasKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BlasKit", targets: ["BlasKit"]),
        .library(name: "BlasCommand", targets: ["BlasCommand"]),
    ],
    targets: [
        .target(name: "BlasKit", linkerSettings: [.linkedLibrary("sqlite3"), .linkedFramework("Accelerate"), .linkedFramework("NaturalLanguage")]),
        .target(name: "BlasCommand", dependencies: ["BlasKit"]),
        .testTarget(name: "BlasKitTests", dependencies: ["BlasKit", "BlasCommand"]),
    ],
    swiftLanguageVersions: [.v5]
)
