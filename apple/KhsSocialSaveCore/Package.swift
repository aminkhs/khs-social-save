// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "KhsSocialSaveCore",
    defaultLocalization: "fa",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "KhsSocialSaveCore",
            targets: ["KhsSocialSaveCore"]
        )
    ],
    targets: [
        .target(
            name: "KhsSocialSaveCore",
            path: "Sources/KhsSocialSaveCore"
        ),
        .testTarget(
            name: "KhsSocialSaveCoreTests",
            dependencies: ["KhsSocialSaveCore"],
            path: "Tests/KhsSocialSaveCoreTests"
        )
    ]
)
