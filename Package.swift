// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "SnapLite",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "SnapLite", targets: ["SnapLite"])],
    targets: [.executableTarget(name: "SnapLite"), .testTarget(name: "SnapLiteTests", dependencies: ["SnapLite"])]
)
