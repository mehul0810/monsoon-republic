// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MonsoonRepublic",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "monsoon-republic", targets: ["MonsoonApplication"])],
    dependencies: [
        .package(url: "https://github.com/mehul0810/aegis-engine.git",
                 revision: "e7f6e49aac61b7960c88235c6328c23dd831288b")
    ],
    targets: [
        .target(name: "MonsoonWorld", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisAssets", package: "aegis-engine"),
        ], path: "World", sources: ["DistrictLayout.swift", "CityPlan.swift", "RegionalAtlas.swift", "RegionalSites.swift", "KesarOutcrop.swift"], resources: [.copy("Districts")]),
        .target(name: "MonsoonAssets", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisAssets", package: "aegis-engine"),
        ], path: "Assets", sources: ["DistrictDecoration.swift"], resources: [.copy("Environment"), .copy("District")]),
        .target(name: "MonsoonMissions", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Game/Missions"),
        .executableTarget(name: "MonsoonApplication", dependencies: [
            "MonsoonWorld", "MonsoonMissions", "MonsoonAssets",
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisPlatform", package: "aegis-engine"),
            .product(name: "AegisMetal", package: "aegis-engine"),
        ], path: "Game/Application"),
        .testTarget(name: "MonsoonTests", dependencies: [
            "MonsoonWorld", "MonsoonMissions", "MonsoonAssets", "MonsoonApplication",
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Tests"),
    ]
)
