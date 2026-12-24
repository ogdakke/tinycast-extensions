// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "tinycast-extensions",
    platforms: [.macOS(.v26)],
    targets: [
        // Copied from Tinycast by scripts/sync-protocol.sh. Never edit.
        .target(name: "TinycastProtocol"),
        .target(name: "ExtensionKit", dependencies: ["TinycastProtocol"]),
        .executableTarget(
            name: "set-audio-device",
            dependencies: ["ExtensionKit"],
            path: "extensions/set-audio-device/Sources"),
        .testTarget(
            name: "SetAudioDeviceTests",
            dependencies: ["set-audio-device", "ExtensionKit"],
            path: "extensions/set-audio-device/Tests"),
    ]
)
