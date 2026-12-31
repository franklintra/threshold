// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ThresholdKit",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [.library(name: "ThresholdKit", targets: ["ThresholdKit"])],
    targets: [
        .target(name: "ThresholdKit", resources: [.process("Resources")]),
        .testTarget(name: "ThresholdKitTests", dependencies: ["ThresholdKit"]),
    ]
)
