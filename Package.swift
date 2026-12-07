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
            name: "CZstd",
            path: "Sources/CZstd",
            exclude: ["LICENSE"],
            publicHeadersPath: "include",
            cSettings: [
                .define("ZSTD_DISABLE_ASM", to: "1")
            ]
        ),
        .target(
            name: "PetitMacCore",
            dependencies: ["CZstd"]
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
