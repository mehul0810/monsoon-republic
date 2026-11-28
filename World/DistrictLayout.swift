import AegisAssets
import AegisCore
import Foundation

public enum DistrictLayout {
    public static let bootstrapRoomIndex = 4

    public static func loadBootstrap() throws -> StreetLayout {
        guard let url = Bundle.module.url(forResource: "bootstrap-v2", withExtension: "json",
                                          subdirectory: "Districts")
        else { throw ScenePackError.resourceMissing }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var bytes = Data()
        while bytes.count <= StreetPack.maximumBytes {
            guard let chunk = try input.read(upToCount: StreetPack.maximumBytes + 1 - bytes.count),
                  !chunk.isEmpty else { break }
            bytes.append(chunk)
        }
        return try StreetPack.decode(bytes)
    }
}
