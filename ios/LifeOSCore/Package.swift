// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LifeOSCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "LifeOSCore", targets: ["LifeOSCore"])],
    targets: [
        .target(name: "LifeOSCore"),
        .testTarget(name: "LifeOSCoreTests", dependencies: ["LifeOSCore"]),
    ]
)
