// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PaperContext",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PaperContext", targets: ["PaperContext"])
    ],
    targets: [
        .target(name: "PaperContext"),
        .testTarget(name: "PaperContextTests", dependencies: ["PaperContext"])
    ]
)
