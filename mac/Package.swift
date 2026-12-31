// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DeskMirror",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MirrorCore"),
        .executableTarget(name: "DeskMirror", dependencies: ["MirrorCore"]),
        .testTarget(name: "MirrorCoreTests", dependencies: ["MirrorCore"]),
        .testTarget(name: "WindowTests", dependencies: ["DeskMirror", "MirrorCore"])
    ]
)
