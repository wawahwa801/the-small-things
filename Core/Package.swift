// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SmallThingsCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "SmallThingsCore", targets: ["SmallThingsCore"])],
    targets: [
        .target(name: "SmallThingsCore"),
        .testTarget(name: "SmallThingsCoreTests", dependencies: ["SmallThingsCore"]),
    ]
)
