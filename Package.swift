// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "MicTrigger",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MicTrigger", targets: ["MicTrigger"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.6"),
    ],
    targets: [
        .executableTarget(
            name: "MicTrigger",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MicTriggerTests",
            dependencies: ["MicTrigger"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
