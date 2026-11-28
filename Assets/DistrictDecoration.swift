import AegisAssets
import AegisCore
import Foundation

public enum DistrictDecoration {
    public static func roomAwning() throws -> SceneMesh {
        guard let url = Bundle.module.url(forResource: "room-awning.mesh", withExtension: "json",
                                          subdirectory: "Environment")
        else { throw ScenePackError.resourceMissing }
        return try StaticMeshPack.read(from: url)
    }
}
