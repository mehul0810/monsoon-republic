import AegisAssets
import AegisCore
import Foundation

public enum DistrictDecoration {
    public static func roomAwning(textured: Bool = true) throws -> SceneMesh {
        let resource = textured ? "room-awning-textured.mesh" : "room-awning.mesh"
        guard let url = Bundle.module.url(forResource: resource, withExtension: "json",
                                          subdirectory: "Environment")
        else { throw ScenePackError.resourceMissing }
        return try StaticMeshPack.read(from: url)
    }
}
