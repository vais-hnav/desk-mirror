// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DeskMirror",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MirrorCore"),
        .testTarget(name: "MirrorCoreTests", dependencies: ["MirrorCore"])
    ]
)
