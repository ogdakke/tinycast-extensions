// swift-tools-version: 6.2
import PackageDescription

let extensions = [
    "brew", "coffee", "color-picker", "search-mdn", "set-audio-device", "svgl", "toothpick",
]

let package = Package(
    name: "tinycast-extensions",
    platforms: [.macOS(.v26)],
    targets: [
        // Copied from Tinycast by scripts/sync-protocol.sh. Never edit.
        .target(name: "TinycastProtocol"),
        .target(name: "ExtensionKit", dependencies: ["TinycastProtocol"]),
        .testTarget(name: "ManifestTests", dependencies: ["TinycastProtocol"]),
    ]
        + extensions.flatMap { id -> [Target] in
            [
                .executableTarget(
                    name: id, dependencies: ["ExtensionKit"], path: "extensions/\(id)/Sources"),
                .testTarget(
                    name: "\(id)-tests", dependencies: [.target(name: id), "ExtensionKit"],
                    path: "extensions/\(id)/Tests"),
            ]
        }
)
