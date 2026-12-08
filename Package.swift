// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SnapLite",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SnapLiteCore", targets: ["SnapLiteCore"]),
        .executable(name: "SnapLite", targets: ["SnapLite"]),
    ],
    targets: [
        .target(name: "SnapLiteCore"),
        .executableTarget(name: "SnapLite", dependencies: ["SnapLiteCore"]),
        .testTarget(name: "SnapLiteCoreTests", dependencies: ["SnapLiteCore"]),
    ]
)
