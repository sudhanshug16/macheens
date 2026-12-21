// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "macheens",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MacheensCore",
            targets: ["MacheensCore"]
        ),
        .executable(
            name: "macheens",
            targets: ["MacheensApp"]
        )
    ],
    targets: [
        .target(
            name: "MacheensCore",
            path: "Sources/MacheensCore"
        ),
        .executableTarget(
            name: "MacheensApp",
            dependencies: ["MacheensCore"],
            path: "Sources/MacheensApp"
        ),
        .testTarget(
            name: "MacheensCoreTests",
            dependencies: ["MacheensCore"],
            path: "Tests/MacheensCoreTests"
        )
    ]
)
