// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HarborCore",
    platforms: [.macOS(.v13), .iOS("26.4")],
    products: [.library(name: "HarborCore", targets: ["HarborCore"])],
    targets: [
        .target(name: "HarborCore"),
        .testTarget(name: "HarborCoreTests", dependencies: ["HarborCore"])
    ]
)
