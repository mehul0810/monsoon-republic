import AegisCore
import MonsoonWorld
import simd

/// Spatial lookup for game-owned room furnishings. Car collision remains the
/// full building footprint. Each cell contains only rooms touching that cell.
enum InhabitedRooms {
  struct Space {
    let name: String
    let bounds: Bounds
    let furniture: [Bounds]
    let clearHeight: Float
    let fixture: V3
    let floor: Float
    let city: CityInteriors.Room?
  }
  private static let cellWidth: Float = 32
  private static func cell(_ p: SIMD2<Float>) -> SIMD2<Int> {
    SIMD2(Int(floor(p.x/cellWidth)),Int(floor(p.y/cellWidth)))
  }
  private static let cells: [SIMD2<Int>: [Space]] = {
    let names = Dictionary(uniqueKeysWithValues:CityAddresses.all.map { ($0.id,$0.name) })
    let city = (CityInteriors.rooms + CityInteriors.galleryRooms).map { room -> Space in
      let use = room.lotIndex.map { CityPlan.lots[$0].use }
      let height: Float = room.coreBuildingIndex != nil ? 2.96 :
        (use == .mill || use == .depot || use == .emergency ? 4.8 : 3.18)
      let p = room.aisle + simd_normalize(room.aisle - room.entry) * 1.4
      return Space(name:names[room.id] ?? room.id,bounds:room.interior.bounds,
        furniture:room.furniture,clearHeight:height,fixture:[p.x,min(3.0,height-0.12),p.y],floor:0,city:room)
    }
    let regional = RegionalHomes.homes.map { h -> Space in
      let p = h.aisle + simd_normalize(h.aisle - h.entry) * 2.0
      let family = CityHouseholds.regionalFamilies.first { $0.address == h.id }
      return Space(name:(family?.surname ?? "Courtyard") + " home",bounds:h.interior.bounds,
        furniture:h.furniture,clearHeight:RegionalHomes.ceilingHeight,fixture:[p.x,h.floorY+RegionalHomes.ceilingHeight-0.12,p.y],floor:h.floorY,city:nil)
    }
    let shops = RegionalShops.shops.map { shop -> Space in
      let p = shop.aisle + simd_normalize(shop.aisle - shop.entry) * 2
      return Space(name:shop.name,bounds:shop.interior.bounds,furniture:shop.furniture,
        clearHeight:RegionalShops.ceilingHeight,fixture:[p.x,shop.floorY+RegionalShops.ceilingHeight-0.12,p.y],floor:shop.floorY,city:nil)
    }
    var result: [SIMD2<Int>: [Space]] = [:]
    for space in city + regional + shops {
      let a = cell(space.bounds.lower - 8), b = cell(space.bounds.upper + 8)
      for z in a.y...b.y { for x in a.x...b.x { result[[x,z],default:[]].append(space) } }
    }
    return result
  }()
  /// A single bounded local light also illuminates people seen through the doorway.
  static func nearestFixture(to point: SIMD2<Float>) -> Space? {
    var selected: Space?, nearest: Float = 12*12
    for room in cells[cell(point)] ?? [] {
      let distance = simd_distance_squared(point, [room.fixture.x, room.fixture.z])
      if distance < nearest { selected = room; nearest = distance }
    }
    return selected
  }

  /// Enclosed regional spaces only. Open-sided roofs still shelter from rain.
  static func regionalBounds(at point: SIMD2<Float>, layout: StreetLayout) -> Bounds? {
    guard layout.footprint == RegionalAtlas.bounds, point.x.isFinite, point.y.isFinite,
          layout.footprint.contains(point) else { return nil }
    if let room = at(point) { return room.bounds }
    // The three original Varsha rooms predate the furnished-room index.
    for index in [1,3,DistrictLayout.bootstrapRoomIndex] {
      if let bounds = layout.interiors[index]?.bounds, bounds.contains(point) { return bounds }
    }
    return nil
  }

  static func at(_ point: SIMD2<Float>) -> Space? {
    cells[cell(point)]?.first { $0.bounds.contains(point) }
  }
}

extension QuarterStreetscape {
  mutating func addRoomFixture(at point: SIMD2<Float>) {
    guard let room = InhabitedRooms.at(point) else { return }
    let lamp = room.fixture
    let top = room.floor + room.clearHeight
    let stem = max(0.04, top - lamp.y)
    box([lamp.x, top-stem/2, lamp.z], [0.07,stem,0.07], .metal, [0.32,0.29,0.23])
    box(lamp, [0.62,0.08,0.31], .metal, [0.37,0.34,0.29])
    box([lamp.x,lamp.y-0.046,lamp.z], [0.54,0.025,0.25], .lampDiffuser, [0.97,0.81,0.60])
  }
}
