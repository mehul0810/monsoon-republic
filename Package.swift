// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MonsoonRepublic",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "monsoon-republic", targets: ["MonsoonApplication"])],
    dependencies: [
        .package(url: "https://github.com/mehul0810/aegis-engine.git",
                 revision: "63e574c1e126e0de83d1fb4a672b9c44ea243d57")
    ],
    targets: [
        .target(name: "MonsoonWorld", dependencies: [
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisAssets", package: "aegis-engine"),
        ], path: "World", sources: ["DistrictLayout.swift"], resources: [.copy("Districts")]),
        .executableTarget(name: "MonsoonApplication", dependencies: [
            "MonsoonWorld",
            .product(name: "AegisCore", package: "aegis-engine"),
            .product(name: "AegisPlatform", package: "aegis-engine"),
            .product(name: "AegisMetal", package: "aegis-engine"),
        ], path: "Game/Application"),
        .testTarget(name: "MonsoonTests", dependencies: [
            "MonsoonWorld",
            .product(name: "AegisCore", package: "aegis-engine"),
        ], path: "Tests"),
    ]
)
