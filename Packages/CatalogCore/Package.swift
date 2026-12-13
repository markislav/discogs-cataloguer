// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CatalogCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CatalogCore", targets: ["CatalogCore"]),
    ],
    targets: [
        .target(name: "CatalogCore"),
        .testTarget(name: "CatalogCoreTests", dependencies: ["CatalogCore"]),
    ]
)
