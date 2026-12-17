// swift-tools-version: 6.0
// KampScoutKit is the shared API layer for the Kamp Scout iOS app.
// It stays free of SwiftUI so `swift test` can run on Linux and in CI.

import PackageDescription

let package = Package(
    name: "KampScoutKit",
    products: [
        .library(name: "KampScoutKit", targets: ["KampScoutKit"]),
    ],
    targets: [
        .target(name: "KampScoutKit"),
        .testTarget(
            name: "KampScoutKitTests",
            dependencies: ["KampScoutKit"],
            exclude: ["Fixtures"]
        ),
    ]
)
