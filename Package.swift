// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "gpiod",
    platforms: [.iOS(.v26), .macOS(.v26)],  // ignored on Linux but editing with Xcode requires it
    products: [
        .library(name: "Cgpiod", targets: ["Cgpiod"]),
        .library(name: "EventPolling", targets: ["EventPolling"]),
        .library(name: "gpiod", targets: ["gpiod"]),
    ],
    dependencies: [],
    targets: [
        .systemLibrary(
            name: "Cgpiod",
        ),
        .target(
            name: "EventPolling",
            dependencies: [],
            swiftSettings: [.strictMemorySafety()],
        ),
        .target(
            name: "gpiod",
            dependencies: [ .byNameItem(name: "Cgpiod", condition: .when(platforms: [.linux])), ],
            swiftSettings: [.strictMemorySafety()],
        ),
    ]
)
