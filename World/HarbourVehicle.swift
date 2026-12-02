import AegisAssets
import AegisCore
import Foundation

/// Parked nose toward −Z. Each vehicle has one shipped source for its render and collision fit.
package enum HarbourVehicle: String, CaseIterable {
    case ambulance = "SagarAmbulance"
    case freight = "SagarContainerHauler"

    package struct Envelope: Decodable {
        package let min, max: SIMD3<Float>
    }

    package struct Catalog: Decodable {
        package let parkedXZ: SIMD2<Float>
        package let wheels: [SIMD3<Float>]
        package let wheelRadius: Float
        package let contactBox, clearanceBox: Envelope
        fileprivate let body, wheel: String

        package var footprint: Bounds {
            Bounds(parkedXZ + SIMD2(contactBox.min.x, contactBox.min.z),
                   parkedXZ + SIMD2(contactBox.max.x, contactBox.max.z))
        }
    }

    private func resource(_ filename: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: filename, withExtension: nil,
                                         subdirectory: "Districts/" + rawValue) else {
            throw ScenePackError.resourceMissing
        }
        return url
    }

    package func load() throws -> Catalog {
        try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: resource("catalog.json")))
    }

    package func meshes(_ catalog: Catalog) throws -> (body: SceneMesh, wheel: SceneMesh) {
        (try StaticMeshPack.read(from: resource(catalog.body)), try StaticMeshPack.read(from: resource(catalog.wheel)))
    }
}
