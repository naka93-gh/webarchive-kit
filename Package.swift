// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "webarchive-kit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "WebArchiveKit", targets: ["WebArchiveKit"]),
        .executable(name: "webarchive", targets: ["webarchive"]),
    ],
    targets: [
        .target(name: "WebArchiveKit"),
        .executableTarget(name: "webarchive", dependencies: ["WebArchiveKit"]),
        // CLIのテストがimportせずにバイナリーを起動するため、依存に含める
        .testTarget(name: "WebArchiveKitTests", dependencies: ["WebArchiveKit", "webarchive"]),
    ]
)
