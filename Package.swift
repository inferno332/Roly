// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Roly",
    platforms: [.macOS(.v14)],
    products: [.library(name: "RolyCore", targets: ["RolyCore"])],
    // Sparkle updates Roly itself from the appcast on GitHub.
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0")],
    targets: [
        .target(name: "RolyCore"),
        // The illustration library: Roly and the module studio plates. No app logic.
        .target(name: "RolyArt", resources: [.copy("Cotton")]),
        .executableTarget(name: "Roly", dependencies: ["RolyCore", "RolyArt", .product(name: "Sparkle", package: "Sparkle")]),
        // Renders the whole illustration library to PNG for review; not part of the app bundle.
        .executableTarget(name: "ArtSheet", dependencies: ["RolyArt"]),
        // Compares Roly's cache search with Mole's; not part of the app bundle.
        .executableTarget(name: "CacheCompare", dependencies: ["RolyCore"]),
        .testTarget(name: "RolyCoreTests", dependencies: ["RolyCore"]),
        // The models of the pages: what they select and move.
        .testTarget(name: "RolyTests", dependencies: ["Roly", "RolyCore"]),
        .testTarget(name: "RolyArtTests", dependencies: ["RolyArt"]),
    ]
)
