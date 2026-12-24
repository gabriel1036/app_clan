// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AppClan",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AppClanCore"),
        .executableTarget(name: "AppClan", dependencies: ["AppClanCore"]),
        .testTarget(name: "AppClanCoreTests", dependencies: ["AppClanCore"]),
    ]
)
