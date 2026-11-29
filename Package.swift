// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MonsoonRepublic",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "monsoon-republic", targets: ["MonsoonApplication"])],
    dependencies: [
        .package(url: "https://github.com/mehul0810/aegis-engine.git",
                 revision: "8c6474cc3ec3c6cd2f4fefd836508d487608de61")
    ],
    targets: [
        .target(name: "MonsoonWorld", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisAssets", package: "aegis-engine"),
        ], path: "World", sources: ["DistrictLayout.swift"], resources: [.copy("Districts")]),
        .target(name: "MonsoonAssets", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisAssets", package: "aegis-engine"),
        ], path: "Assets", sources: ["DistrictDecoration.swift"], resources: [.copy("Environment")]),
        .target(name: "MonsoonPlaster", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Art/Materials/worn-exterior-plaster", exclude: ["README.md"], sources: ["PlasterAsset.swift"],
           resources: [.copy("base-color-srgb.png"), .copy("metallic-roughness-linear.png")]),
        .target(name: "MonsoonMissions", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Game/Missions"),
        .executableTarget(name: "MonsoonApplication", dependencies: [
            "MonsoonWorld", "MonsoonMissions", "MonsoonAssets", "MonsoonPlaster",
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisPlatform", package: "aegis-engine"),
            .product(name: "AegisMetal", package: "aegis-engine"),
        ], path: "Game/Application"),
        .testTarget(name: "MonsoonTests", dependencies: [
            "MonsoonWorld", "MonsoonMissions", "MonsoonAssets", "MonsoonPlaster", "MonsoonApplication",
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Tests"),
    ]
)
