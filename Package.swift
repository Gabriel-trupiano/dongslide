// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dongslide",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DongslideCore"),
        .executableTarget(name: "dongslide", dependencies: ["DongslideCore"]),
        .testTarget(name: "DongslideCoreTests", dependencies: ["DongslideCore"]),
    ]
)
