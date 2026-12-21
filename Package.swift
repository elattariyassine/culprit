// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Culprit",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CulpritCore"),
        .testTarget(name: "CulpritTests", dependencies: ["CulpritCore"]),
    ]
)
