// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CharlesCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "CharlesCore", targets: ["CharlesCore"])],
    targets: [
        .target(name: "CharlesCore"),
        .testTarget(name: "CharlesCoreTests", dependencies: ["CharlesCore"]),
    ]
)
