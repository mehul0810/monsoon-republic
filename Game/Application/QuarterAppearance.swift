import AegisCore
import AegisMetal
import Foundation
import ImageIO
import MonsoonAssets
import MonsoonWorld

/// Appearance shared by native play, the route capture, and the timed offscreen route.
struct QuarterAppearance {
    enum Failure: Error { case invalidMaterial }
    let frontage: StreetFrontageMaterial
    let surfaces = StreetInstancedMaterials(road: .init(metallic: 0, roughness: 0.70),
                                            vehicleBody: .init(metallic: 0, roughness: 0.34))
    let shadows = StreetDirectionalShadow(center: [5, 1, 4], radius: 18, filtering: .filtered)
    let environment = StreetEnvironment(upperRadiance: [0.18, 0.20, 0.22], lowerRadiance: [0.07, 0.065, 0.06])

    init() throws {
        // These two known opaque, 8-bit RGBA PNGs already contain the intended
        // channel bytes. Read the decoded provider without a display-color transform.
        func pixels(_ name: String) throws -> [UInt8] {
            let url = try DistrictDecoration.quarterResource(name, extension: "png")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  image.width == 256, image.height == 256, image.bitsPerComponent == 8,
                  image.bitsPerPixel == 32, image.bytesPerRow == 1024,
                  let bytes = image.dataProvider?.data, CFDataGetLength(bytes) == 262144,
                  let address = CFDataGetBytePtr(bytes) else { throw Failure.invalidMaterial }
            return Array(UnsafeBufferPointer(start: address, count: 262144))
        }
        guard let base = try SceneMesh.BaseColor(width: 256, height: 256, rgba: pixels("base-color-srgb")),
              let map = try SceneMesh.LinearTexture(width: 256, height: 256, rgba: pixels("metallic-roughness-linear")),
              let factors = SceneMesh.MetallicRoughness(metallic: 0, roughness: 1),
              let wall = StreetFrontageMaterial(buildingIndex: DistrictLayout.bootstrapRoomIndex, baseColor: base,
                                                 metallicRoughnessMap: map, factors: factors, metersPerTile: 2)
        else { throw Failure.invalidMaterial }
        frontage = wall
    }

    func renderer(layout: StreetLayout, art: SceneMesh, light: ScenePointLight?, occluders: CameraOccluders,
                  continuity: StreetCameraContinuityOptions) throws -> StreetRenderer {
        try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout, decoration: art, pointLight: light,
                           cameraOccluders: occluders, cameraContinuity: continuity, instancedMaterials: surfaces,
                           frontageMaterial: frontage, directionalShadow: shadows, environment: environment)
    }
}
