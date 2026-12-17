// swift-tools-version: 6.0
import PackageDescription

// The parts of Margin that don't need the app around them, so they can be tested with `swift test`.
let package = Package(
    name: "MarginKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MarginKit", targets: ["MarginKit"])
    ],
    targets: [
        .target(name: "MarginKit"),
        .testTarget(name: "MarginKitTests", dependencies: ["MarginKit"])
    ],
    swiftLanguageModes: [.v5]
)
