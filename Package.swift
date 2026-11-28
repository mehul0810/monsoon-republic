// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MonsoonRepublic",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "monsoon-republic", targets: ["MonsoonApplication"])],
    dependencies: [
        .package(url: "https://github.com/mehul0810/aegis-engine.git",
                 revision: "d45a9105ffd6085e6791e6b66a846d4273907f6f")
    ],
    targets: [
        .target(name: "MonsoonWorld", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisAssets", package: "aegis-engine"),
        ], path: "World", sources: ["DistrictLayout.swift"], resources: [.copy("Districts")]),
        .target(name: "MonsoonMissions", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Game/Missions"),
        .executableTarget(name: "MonsoonApplication", dependencies: [
            "MonsoonWorld", "MonsoonMissions",
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisPlatform", package: "aegis-engine"),
            .product(name: "AegisMetal", package: "aegis-engine"),
        ], path: "Game/Application"),
        .testTarget(name: "MonsoonTests", dependencies: [
            "MonsoonWorld", "MonsoonMissions",
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Tests"),
    ]
)
