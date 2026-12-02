// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BuildUI",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BuildUI", targets: ["BuildUI"]),
    ],
    targets: [
        .target(name: "BuildUI"),
        .testTarget(name: "BuildUITests", dependencies: ["BuildUI"]),
    ]
)
