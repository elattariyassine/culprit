// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Culprit",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CulpritCore"),
        .executableTarget(name: "Culprit", dependencies: ["CulpritCore"]),
        .executableTarget(name: "probe", dependencies: ["CulpritCore"]),
        .testTarget(name: "CulpritTests", dependencies: ["Culprit", "CulpritCore"]),
    ]
)
