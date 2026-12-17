import AegisAssets
import AegisCore
import Foundation

public enum DistrictLayout {
    public static let bootstrapRoomIndex = 4

    public static func bootstrapPointLight(in layout: StreetLayout) -> ScenePointLight? {
        guard let room = layout.interiors[bootstrapRoomIndex] else { return nil }
        return ScenePointLight(position: [16.25, 1.85, 7], linearColor: [1, 0.53, 0.22],
                               range: 10, intensity: 8, region: room.bounds)
    }

    public static func loadBootstrap() throws -> StreetLayout {
        try load("bootstrap-v2")
    }

    package static func loadQuarterFixture() throws -> StreetLayout {
        try load("varsha-quarter")
    }

    public static func loadQuarter() throws -> StreetLayout {
        let core = try loadQuarterFixture()
        var interiors = core.interiors
        for room in CityInteriors.rooms {
            guard let index = room.lotIndex else { preconditionFailure("Missing city lot index") }
            interiors[core.buildings.count + index] = room.interior
        }
        for room in CityInteriors.galleryRooms {
            guard let index = room.coreBuildingIndex, core.buildings[index] == room.interior.bounds
            else { preconditionFailure("Gallery does not match fixture") }
            interiors[index] = room.interior
        }
        return StreetLayout(footprint: CityPlan.bounds, buildings: core.buildings + CityPlan.lots.map(\.bounds) + CityPlan.trees.map(\.bed),
                            playerStart: core.playerStart, carStart: core.carStart, goal: core.goal,
                            interiors: interiors)
    }

    public static func loadRegion() throws -> StreetLayout {
        let city = try loadQuarter()
        var interiors = city.interiors
        for home in RegionalHomes.homes { interiors[city.buildings.count + home.siteIndex] = home.interior }
        for shop in RegionalShops.shops { interiors[city.buildings.count + shop.siteIndex] = shop.interior }
        let furniture = RegionalHomes.homes.flatMap(\.furniture)
        let parkedVehicles = try ParkedVehicle.allCases.map { try $0.load().footprint }
        let train = RegionalAtlas.sangamTrain.map { [$0] } ?? []
        let fronts = DenseCoast.shade + DenseCoast.buildings.map { $0.lot.bounds }
        return StreetLayout(footprint: RegionalAtlas.bounds,
                            buildings: city.buildings + RegionalAtlas.sites.map(\.bounds) + [RegionalAtlas.berthLip] + furniture + SagarWorkShelter.obstacles + parkedVehicles + RegionalAtlas.CoastMarket.obstacles
                                + (RegionalAtlas.landscape ? RegionalFlyover.obstacles : [])
                                + train + RegionalAtlas.promenadePalms + RegionalAtlas.infillBlocks.map(\.bounds) + fronts,
                            playerStart: DenseCoast.enabled ? DenseCoast.start : city.playerStart,
                            carStart: DenseCoast.enabled ? DenseCoast.vehicle : city.carStart,
                            goal: DenseCoast.enabled ? [1178,280.1] : city.goal, interiors: interiors)
    }

    private static func load(_ resource: String) throws -> StreetLayout {
        guard let url = Bundle.module.url(forResource: resource, withExtension: "json",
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
