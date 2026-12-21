// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Refract",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "RefractCore", targets: ["RefractCore"]),
        .library(name: "RefractBridge", targets: ["RefractBridge"]),
        .executable(name: "refract-cli", targets: ["RefractCLI"]),
        .executable(name: "refract-helper", targets: ["RefractHelper"]),
        .executable(name: "Refract", targets: ["RefractApp"])
    ],
    targets: [
        .target(
            name: "RefractCore",
            path: "Sources/RefractCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "RefractBridge",
            dependencies: ["RefractCore"],
            path: "Sources/RefractBridge",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "RefractCLI",
            dependencies: ["RefractCore"],
            path: "Sources/RefractCLI",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "RefractHelper",
            dependencies: ["RefractCore", "RefractBridge"],
            path: "Sources/RefractHelper",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "RefractApp",
            dependencies: ["RefractCore", "RefractBridge"],
            path: "Sources/RefractApp",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "RefractCoreTests",
            dependencies: ["RefractCore", "RefractBridge"],
            path: "Tests/RefractCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
