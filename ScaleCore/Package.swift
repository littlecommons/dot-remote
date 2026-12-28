// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ScaleCore",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [.library(name: "ScaleCore", targets: ["ScaleCore"])],
    targets: [
        .target(name: "ScaleCore"),
        .testTarget(name: "ScaleCoreTests", dependencies: ["ScaleCore"], resources: [.copy("Fixtures")])
    ]
)
