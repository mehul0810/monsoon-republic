import AegisAssets
import AegisCore
import Foundation

/// Local mesh noses point toward −Z. Each vehicle has one shipped source for its render and collision fit.
package enum ParkedVehicle: String, CaseIterable {
    case ambulance = "SagarAmbulance"
    case freight = "SagarContainerHauler"

    case cityBus = "WestStationBus"
    case pickup = "ParcelPickup"

    package enum Facing: String, Decodable { case north, east }

    package struct Envelope: Decodable {
        package let min, max: SIMD3<Float>
    }

    package struct Catalog: Decodable {
        package let parkedXZ: SIMD2<Float>
        private let facing: Facing?
        package var yaw: Float { facing == .east ? -.pi / 2 : 0 }
        package func worldXZ(_ local: SIMD3<Float>) -> SIMD2<Float> {
            parkedXZ + (facing == .east ? SIMD2(-local.z, local.x) : SIMD2(local.x, local.z))
        }

        package let wheels: [SIMD3<Float>]
        package let wheelRadius: Float
        package let contactBox, clearanceBox: Envelope
        fileprivate let body, wheel: String

        package var footprint: Bounds {
            let a = worldXZ(contactBox.min), b = worldXZ(contactBox.max)
            return Bounds([min(a.x,b.x), min(a.y,b.y)], [max(a.x,b.x), max(a.y,b.y)])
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
