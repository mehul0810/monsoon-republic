import AegisAssets
import AegisCore
import Foundation

/// Static, nose toward −Z. Rendering and collision read the same shipped catalogue.
package struct SagarAmbulance: Decodable {
    package struct Envelope: Decodable {
        package let min, max: SIMD3<Float>
    }

    package let parkedXZ: SIMD2<Float>
    package let wheels: [SIMD3<Float>]
    package let wheelRadius: Float
    package let contactBox, clearanceBox: Envelope
    private let body, wheel: String

    private static func resource(_ filename: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: filename, withExtension: nil,
                                           subdirectory: "Districts/SagarAmbulance") else {
            throw ScenePackError.resourceMissing
        }
        return url
    }

    package static func load() throws -> Self {
        try JSONDecoder().decode(Self.self, from: Data(contentsOf: resource("catalog.json")))
    }

    package func meshes() throws -> (body: SceneMesh, wheel: SceneMesh) {
        (try StaticMeshPack.read(from: Self.resource(body)), try StaticMeshPack.read(from: Self.resource(wheel)))
    }

    package var footprint: Bounds {
        Bounds(parkedXZ + SIMD2(contactBox.min.x, contactBox.min.z),
               parkedXZ + SIMD2(contactBox.max.x, contactBox.max.z))
    }
}
