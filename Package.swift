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
    targets: [
        .target(
            name: "PetitMacCore"
        ),
        .executableTarget(
            name: "PetitMac",
            dependencies: ["PetitMacCore"]
        ),
        .testTarget(
            name: "PetitMacCoreTests",
            dependencies: ["PetitMacCore"]
        ),
    ]
)
