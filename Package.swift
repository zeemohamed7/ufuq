// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UfuqModels",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "UfuqModels", targets: ["UfuqModels"])],
    targets: [
        .target(name: "UfuqModels"),
        .testTarget(name: "UfuqModelsTests", dependencies: ["UfuqModels"])
    ]
)
