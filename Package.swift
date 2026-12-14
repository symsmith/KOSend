// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KOSend",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "KOSendCore"),
        .executableTarget(name: "KOSend", dependencies: ["KOSendCore"]),
        .testTarget(name: "KOSendCoreTests", dependencies: ["KOSendCore"]),
    ],
    swiftLanguageModes: [.v6]
)
