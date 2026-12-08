// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SnapLite",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SnapLiteCore", targets: ["SnapLiteCore"]),
        .executable(name: "SnapLite", targets: ["SnapLite"]),
        .executable(name: "snaplite-cli", targets: ["snaplite-cli"]),
    ],
    targets: [
        .target(name: "SnapLiteCore"),
        .executableTarget(name: "SnapLite", dependencies: ["SnapLiteCore"]),
        .executableTarget(
            name: "snaplite-cli",
            dependencies: ["SnapLiteCore"],
            path: "Sources/snaplite-cli"
        ),
        .testTarget(name: "SnapLiteCoreTests", dependencies: ["SnapLiteCore"]),
    ]
)
