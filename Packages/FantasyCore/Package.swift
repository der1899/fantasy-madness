// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FantasyCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "FantasyCore", targets: ["FantasyCore"]),
    ],
    targets: [
        .target(name: "FantasyCore"),
        .testTarget(name: "FantasyCoreTests", dependencies: ["FantasyCore"]),
    ]
)
