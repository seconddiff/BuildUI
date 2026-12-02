// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BuildUI",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BuildUI", targets: ["BuildUI"]),
        .library(name: "BuildUITesting", targets: ["BuildUITesting"]),
    ],
    targets: [
        .target(name: "BuildUI"),
        .target(name: "BuildUITesting", dependencies: ["BuildUI"]),
        .testTarget(name: "BuildUITests", dependencies: ["BuildUI", "BuildUITesting"]),
        // Compiled the way a new Xcode 26 app is: main actor by default, approachable concurrency.
        // It checks the README's examples build in such an app.
        .testTarget(
            name: "AppStyleTests",
            dependencies: ["BuildUI", "BuildUITesting"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
                .enableUpcomingFeature("InferIsolatedConformances"),
            ]
        ),
    ]
)
