// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RenovateCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "RenovateCore", targets: ["RenovateCore"])],
    targets: [.target(name: "RenovateCore"),
              .testTarget(name: "RenovateCoreTests", dependencies: ["RenovateCore"])]
)
