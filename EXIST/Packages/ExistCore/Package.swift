// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExistCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ExistCore", targets: ["ExistCore"]),
        .executable(name: "exist-preview", targets: ["ExistPreview"]),
    ],
    targets: [
        .target(name: "ExistCore"),
        .executableTarget(name: "ExistPreview", dependencies: ["ExistCore"]),
        .testTarget(name: "ExistCoreTests", dependencies: ["ExistCore"]),
    ]
)
