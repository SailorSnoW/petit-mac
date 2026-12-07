// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PetitMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PetitMacCore",
            targets: ["PetitMacCore"]
        ),
        .executable(
            name: "PetitMac",
            targets: ["PetitMac"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1")
    ],
    targets: [
        .binaryTarget(
            name: "PetitZstdFFI",
            path: "rust/target/PetitZstdFFI.xcframework"
        ),
        .target(
            name: "PetitMacCore",
            dependencies: ["PetitZstdFFI"]
        ),
        .executableTarget(
            name: "PetitMac",
            dependencies: [
                "PetitMacCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ]
        ),
        .testTarget(
            name: "PetitMacCoreTests",
            dependencies: ["PetitMacCore"]
        ),
    ]
)
