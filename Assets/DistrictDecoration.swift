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
    public static var localKavyaPack: URL? {
        if let path = ProcessInfo.processInfo.environment["MONSOON_KAVYA_PACK"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        guard Bundle.main.object(forInfoDictionaryKey: "MonsoonLocalKavya") as? Bool == true,
              let resources = Bundle.main.resourceURL else { return nil }
        return resources.appendingPathComponent("KavyaPreview", isDirectory: true)
    }

    private static let localKavyaFiles: Set<String> = [
        "kavya-photo.mesh.json", "kavya-photo-face.mesh.json",
        "kavya-photo-outfit.mesh.json", "kavya-photo-shoes.mesh.json", "kavya-photo-groom.mesh.json",
        "kavya-photo.poses", "kavya-photo.feet",
        "kavya-photo.look", "kavya-photo.greet", "kavya-photo.phone",
        "kavya-photo-body-base.rgba", "kavya-photo-body-normal.rgba",
        "kavya-photo-body-roughness.rgba", "kavya-photo-head-base.rgba",
        "kavya-photo-head-normal.rgba", "kavya-photo-head-roughness.rgba",
        "kavya-photo-skin-detail.rgba"
    ]

    public static func quarterResource(_ name: String, extension ext: String) throws -> URL {
        try quarterResource(name, extension: ext, localPack: localKavyaPack)
    }

    static func quarterResource(_ name: String, extension ext: String, localPack: URL?) throws -> URL {
        // Resources are single filenames. Reject traversal before either lookup path.
        guard !name.isEmpty, !ext.isEmpty, name != ".", name != "..",
              ext != ".", ext != "..",
              !name.contains("/"), !name.contains("\\"), !name.contains("\0"),
              !ext.contains("/"), !ext.contains("\\"), !ext.contains("\0") else {
            throw ScenePackError.resourceMissing
        }
        let filename = name + "." + ext
        if localKavyaFiles.contains(filename), let pack = localPack {
            let directory = pack.standardizedFileURL.resolvingSymlinksInPath()
            let candidate = directory.appendingPathComponent(filename, isDirectory: false)
            let resolved = candidate.resolvingSymlinksInPath()
            guard resolved.deletingLastPathComponent() == directory,
                  let attributes = try? FileManager.default.attributesOfItem(atPath: candidate.path),
                  attributes[.type] as? FileAttributeType == .typeRegular else {
                throw ScenePackError.resourceMissing
            }
            return candidate
        }
        guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "District")
        else { throw ScenePackError.resourceMissing }
        return url
    }

    /// Regional cast shares the original 512px skin maps even when a local
    /// optional high-resolution Kavya preview is installed.
    public static func bundledQuarterRaster(_ name: String, size: Int) throws -> Data {
        let url = try quarterResource(name, extension: "rgba", localPack: nil)
        return try RawRGBA8Raster.read(from: url, width: size, height: size)
    }

    public static var regionalCastDirectory: URL? {
        Bundle.module.resourceURL?.appendingPathComponent("District", isDirectory: true)
            .appendingPathComponent("RegionalCast", isDirectory: true)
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
