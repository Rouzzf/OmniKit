// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OmniKit",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "OmniKitCore",
            targets: ["OmniKitCore"]
        ),
        .executable(
            name: "OmniKit",
            targets: ["OmniKit"]
        )
    ],
    targets: [
        .target(
            name: "OmniKitCore",
            path: "Sources/OmniKitCore",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "OmniKit",
            dependencies: ["OmniKitCore"],
            path: "Sources/OmniKit"
        ),
        .testTarget(
            name: "OmniKitTests",
            dependencies: ["OmniKitCore"],
            path: "Tests/OmniKitTests"
        )
    ]
)
