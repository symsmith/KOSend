// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KindleSend",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "KindleSendCore"),
        .executableTarget(name: "KindleSend", dependencies: ["KindleSendCore"]),
        .testTarget(name: "KindleSendCoreTests", dependencies: ["KindleSendCore"]),
    ],
    swiftLanguageModes: [.v6]
)
