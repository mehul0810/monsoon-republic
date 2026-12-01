import AegisAssets
import AegisCore
import Foundation

public enum DistrictDecoration {
    public enum CameraBoundsError: Error { case invalidAwning }

    public static func roomAwning(textured: Bool = true) throws -> SceneMesh {
        let resource = textured ? "room-awning-textured.mesh" : "room-awning.mesh"
        guard let url = Bundle.module.url(forResource: resource, withExtension: "json",
                                          subdirectory: "Environment")
        else { throw ScenePackError.resourceMissing }
        return try StaticMeshPack.read(from: url)
    }

    /// Offline-built route art shares one draw; the awning remains the camera occluder.
    public static func routeDecoration(textured: Bool = true) throws -> SceneMesh {
        let resource = textured ? "route-decoration.mesh" : "route-decoration-untextured.mesh"
        guard let url = Bundle.module.url(forResource: resource, withExtension: "json",
                                          subdirectory: "Environment") else { throw ScenePackError.resourceMissing }
        return try StaticMeshPack.read(from: url)
    }

    /// The awning's own world-space bounds affect the camera only, never movement collision.
    public static func roomAwningCameraVolume(for mesh: SceneMesh) throws -> CameraOccluders.Volume {
        guard let first = mesh.vertices.first else { throw CameraBoundsError.invalidAwning }
        var lower = first.position
        var upper = first.position
        for vertex in mesh.vertices.dropFirst() {
            for axis in 0..<3 {
                lower[axis] = min(lower[axis], vertex.position[axis])
                upper[axis] = max(upper[axis], vertex.position[axis])
            }
        }
        guard let volume = CameraOccluders.Volume(lower: lower, upper: upper) else {
            throw CameraBoundsError.invalidAwning
        }
        return volume
    }

    public static func roomAwningCameraOccluders(for mesh: SceneMesh) throws -> CameraOccluders {
        guard let occluders = CameraOccluders([try roomAwningCameraVolume(for: mesh)]) else {
            throw CameraBoundsError.invalidAwning
        }
        return occluders
    }

}

extension DistrictDecoration {
    public static func quarterResource(_ name: String, extension ext: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "District")
        else { throw ScenePackError.resourceMissing }
        return url
    }

    public static func quarterRaster(_ name: String, size: Int) throws -> Data {
        let url = try quarterResource(name, extension: "rgba")
        return try RawRGBA8Raster.read(from: url, width: size, height: size)
    }

    public static func quarterArt() throws -> SceneMesh {
        try StaticMeshPack.read(from: quarterResource("varsha.mesh", extension: "json"))
    }
}

extension DistrictDecoration {
    public static func authoredMesh(_ filename: String) throws -> SceneMesh {
        try StaticMeshPack.read(from: quarterResource(filename + ".mesh", extension: "json"))
    }
}
