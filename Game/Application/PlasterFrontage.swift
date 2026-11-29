import AegisCore
import AegisMetal
import Foundation
import MonsoonPlaster
import MonsoonWorld

enum PlasterFrontage {
    static func load() throws -> StreetFrontageMaterial {
        let maps = try PlasterAsset.load()
        guard let factors = SceneMesh.MetallicRoughness(metallic: 0, roughness: 1),
              let material = StreetFrontageMaterial(buildingIndex: DistrictLayout.bootstrapRoomIndex,
                  baseColor: maps.base, metallicRoughnessMap: maps.material, factors: factors, metersPerTile: 2) else {
            throw Failure.invalidMaterial
        }
        return material
    }
    enum Failure: LocalizedError {
        case invalidMaterial
        var errorDescription: String? { "invalid room-frontage material configuration" }
    }
}
