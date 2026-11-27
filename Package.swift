// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AssetManager",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AssetManagerCore", targets: ["AssetManagerCore"]),
        .executable(name: "AssetManager", targets: ["AssetManagerApp"])
    ],
    targets: [
        .target(
            name: "AssetManagerCore",
            path: "Sources/AssetManagerCore"
        ),
        .executableTarget(
            name: "AssetManagerApp",
            dependencies: ["AssetManagerCore"],
            path: "Sources/AssetManagerApp",
            linkerSettings: [
                .linkedFramework("AVKit"),
                .linkedFramework("QuickLookUI")
            ]
        ),
        .executableTarget(
            name: "AssetManagerVerify",
            dependencies: ["AssetManagerCore"],
            path: "Sources/AssetManagerVerify"
        )
    ]
)
