import AegisCore
import MonsoonWorld
import simd

typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>

struct QuarterVertex {
  var p: V4
  var n: V4
  var uv: SIMD4<Float>
  var tint: V4
  init(_ p: V3, _ n: V3, _ uv: SIMD2<Float>, _ tint: V3) {
    self.p = V4(p, 1)
    self.n = V4(n, 0)
    self.uv = [uv.x, uv.y, 0, 0]
    self.tint = V4(tint, 1)
  }
}

// Game-owned kit for the existing 43 surveyed lots. Sizes and recesses are metres.
struct QuarterStreetscape {
  // Shared by the lamp geometry and Metal's night lighting. Keep the pole
  // bases on the full-height footway, clear of all dropped kerbs.
  static let lampStations: [Float] = [-89,-57,-35,-19,-3,12,33,74,111]
  static let roadSurfaceY: Float = 0.036
  static let roadHalfExtent: SIMD2<Float> = [7.9, 250]
  enum Finish: Int, CaseIterable {
    case plaster = 1
    case asphalt, cement, window, painted, metal, wood, marking, glazedTile
    case shopFloor = 11
    case lampDiffuser
    case cupGlass = 16
    case tea, stream, tapLever, displayGlass, streetLamp
    case limeRender = 25, castConcrete, firedBrick, distantLand, quaySlab, harbourWater, cabinGlass, regionalGround
    case apartmentWindow = 34
    case sangamWallTile = 42
    case phoneScreen = 43
    case bungalowOak = 48
    case bungalowScreen = 49, bungalowWater, bungalowFabric, bungalowCeramic, bungalowLamp, bungalowStone
    case bedroomRug = 55, bedroomCurtain, gardenLeaf, gardenSpray, bedroomDuvet, bedroomThrow, bedroomPrint, gardenUnderstory
    case bungalowDamp = 75
    case bungalowLawn = 80, gardenPaving, treeLeaves, treeTrunk
    case districtLeaf = 91, brocade, silkFascia
    case coastalBough = 95
    case wovenBamboo = 35
    case sangamTerrazzo = 41
  }
  // Only the near street-facing planes contribute to the hatch's local reflection.
  // Bounds, height, bay spacing and pigment come from the same visible facade.
  struct ReflectedFacade {
    var extent: V4
    var pigmentAndBay: V4
  }
  var reflectedFacades: [ReflectedFacade] = []
  var batches: [Finish: [QuarterVertex]] = [:]
  var regionalPaintedPrefix: Int?
  mutating func quad(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ finish: Finish, _ color: V3,
                     paving: Bool = false) {
    let n = simd_normalize(simd_cross(b - a, c - a))
    let points = [a, b, c, a, c, d]
    batches[finish, default: []] += points.map { p in
      let u: SIMD2<Float> =
        abs(n.y) > 0.7 ? [p.x, p.z] : abs(n.x) > 0.7 ? [p.z, p.y] : [p.x, p.y]
      var vertex = QuarterVertex(p,n,u*0.5,color)
      if paving && finish == .cement { vertex.uv.z = 1 }
      return vertex
    }
  }
  mutating func box(_ center: V3, _ size: V3, _ f: Finish, _ rgb: V3) {
    let a = center - size * 0.5
    let b = center + size * 0.5
    let p = V3(a.x, a.y, b.z)
    let q = V3(b.x, a.y, b.z)
    let r = V3(a.x, b.y, b.z)
    let s = V3(b.x, a.y, a.z)
    let u = V3(a.x, b.y, a.z)
    let v = V3(b.x, b.y, a.z)
    quad(p, q, b, r, f, rgb)
    quad(s, a, u, v, f, rgb)
    quad(a, p, r, u, f, rgb)
    quad(q, s, v, b, f, rgb)
    quad(u, r, b, v, f, rgb)
    quad(a, s, q, p, f, rgb)
  }
  mutating func wall(_ b: Bounds, _ lo: Float, _ hi: Float, _ f: Finish, _ color: V3) {
    let c = (b.lower + b.upper) * 0.5
    let d = b.upper - b.lower
    box([c.x, (lo + hi) / 2, c.y], [d.x, hi - lo, d.y], f, color)
  }
  // Fittings on the two solid street wall segments stay clear of the tea shop door.
  mutating func teaFront(_ room: StreetInterior) {
    let front = room.bounds.lower.x
    let lo = room.bounds.lower.y
    let hi = room.bounds.upper.y
    let timber = V3(0.208, 0.095, 0.044)
    let teak = V3(0.323, 0.183, 0.089)
    let glaze = V3(0.095, 0.21, 0.19)
    let stone = V3(0.39, 0.32, 0.22)
    for segment in room.streetFacingWalls {
      let z = (segment.lower.y + segment.upper.y) / 2
      let length = segment.upper.y - segment.lower.y
      // Protective glazed tile dado. Offset every other course and clip the end tiles at the jambs.
      for row in 0..<4 {
        let width: Float = 0.33
        let offset: Float = row.isMultiple(of: 2) ? 0 : width / 2
        for col in 0...Int(ceil(length / width)) {
          let a = max(segment.lower.y, segment.lower.y - offset + Float(col) * width)
          let b = min(segment.upper.y, segment.lower.y - offset + Float(col + 1) * width)
          if b - a < 0.025 { continue }
          let patina = Float((row * 3 + col * 7) % 9) / 45
          box(
            [front - 0.021, 0.125 + 0.17 * Float(row), (a + b) / 2], [0.047, 0.161, b - a - 0.008],
            .glazedTile, glaze * (0.84 + patina))
        }
      }
      box([front - 0.041, 0.748, z], [0.103, 0.052, length], .cement, stone)
      box([front - 0.04, 2.76, z], [0.12, 0.085, length], .wood, timber)
    }
    // Display cabinets, inset dark backs, divided lights and stock sheltered by a projecting drip rail.
    for (z, width) in VarshaTeaApertures.displayBays(in: room) {
      // Open display bays have a 24 cm masonry reveal and a single front pane.
      // Shelves and tins on the inner side remain visible from the street.
      let glass = front - 0.187
      quad(
        [glass, VarshaTeaApertures.glassBottom, z - width / 2], [glass, VarshaTeaApertures.glassBottom, z + width / 2],
        [glass, VarshaTeaApertures.glassTop, z + width / 2], [glass, VarshaTeaApertures.glassTop, z - width / 2], .displayGlass,
        [0.79, 0.85, 0.84])
      for sign: Float in [-1, 1] {
        box([front - 0.135, 1.68, z + sign * width / 2], [0.16, 1.69, 0.064], .wood, teak)
      }
      for y: Float in [0.91, 1.39, 1.96, 2.47] {
        box([front - 0.147, y, z], [0.168, 0.045, width + 0.07], .wood, teak)
      }
      for row in 0..<2 {
        for col in 0..<4 {
          let height = 0.18 + Float((col + row) % 3) * 0.035
          let place = z - width * 0.35 + Float(col) * width * 0.227
          let sill: Float = row == 0 ? 0.937 : 1.418
          let tin = col % 2 == 0 ? V3(0.31, 0.128, 0.061) : V3(0.36, 0.31, 0.19)
          box(
            [front - 0.142, sill + height / 2, place], [0.065, height, width * 0.12], .painted, tin)
          box(
            [front - 0.150, sill + height, place], [0.08, 0.021, width * 0.13], .metal,
            [0.32, 0.285, 0.22])
        }
      }
      box([front - 0.177, 1.67, z], [0.052, 1.55, 0.032], .wood, timber)
      box([front - 0.154, 2.56, z], [0.31, 0.076, width + 0.21], .cement, stone)
    }
    // The sign already carries the tea shop's name. Give its enamel panel a recessed frame.
    for y: Float in [1.66, 2.18] {
      box([front - 0.059, y, 3.30], [0.11, 0.043, 2.61], .wood, timber)
    }
    for z: Float in [2.02, 4.58] {
      box([front - 0.059, 1.92, z], [0.11, 0.55, 0.052], .wood, timber)
    }
    // Clay coping and stepped parapet create a shop-scale silhouette above the awning.
    let length = hi - lo
    box(
      [front + 0.11, 3.71, (lo + hi) / 2], [0.26, 0.34, length], .plaster, [0.51, 0.375, 0.255])
    box([front + 0.09, 3.91, (lo + hi) / 2], [0.38, 0.095, length + 0.11], .cement, stone)
    for z: Float in [lo + 0.19, lo + 3.82, hi - 0.19] {
      box([front + 0.085, 3.81, z], [0.39, 0.48, 0.36], .plaster, [0.60, 0.44, 0.30])
      box([front + 0.07, 4.07, z], [0.46, 0.092, 0.45], .cement, stone)
    }
    for z in [lo + 0.39, hi - 0.34] {
      box([front - 0.078, 1.76, z], [0.088, 3.31, 0.092], .metal, [0.16, 0.15, 0.12])
      for y: Float in [0.54, 1.47, 2.48] {
        box([front - 0.084, y, z], [0.119, 0.043, 0.131], .metal, [0.28, 0.245, 0.18])
      }
    }
  }

  // The immediate residential neighbor has shaded galleries. The other corner is a
  // workshop with a screened stair and sheet-metal rain hood. Upper works clear the pavement.
  mutating func gallery(_ bounds: Bounds, streetEdge: Float, side: Float, level: Int) {
    let length = bounds.upper.y - bounds.lower.y - 0.84
    let z = (bounds.lower.y + bounds.upper.y) / 2
    let y = Float(level) * 2.96 + 0.16
    let lip = streetEdge + side * 0.78
    let warmStone = V3(0.49, 0.401, 0.295)
    box([streetEdge + side * 0.37, y, z], [0.85, 0.165, length], .cement, warmStone)
    box([lip, y + 0.57, z], [0.047, 0.057, length], .metal, [0.112, 0.143, 0.13])
    box([lip, y + 0.95, z], [0.073, 0.067, length], .wood, [0.245, 0.142, 0.083])
    for j in 0...Int(length / 0.34) {
      let at = z - length / 2 + Float(j) * length / Float(Int(length / 0.34))
      box([lip, y + 0.51, at], [0.035, 0.86, 0.031], .metal, [0.12, 0.145, 0.131])
    }
    for end: Float in [-1, 1] {
      box(
        [streetEdge + side * 0.40, y + 0.55, z + end * (length / 2 - 0.09)], [0.82, 0.98, 0.17],
        .plaster, [0.48, 0.38, 0.265])
    }
  }

  init() {}

  init(_ layout: StreetLayout) {
    let curb: V3 = [0.39, 0.365, 0.31]
    let iron: V3 = [0.072, 0.084, 0.085]
    wall(layout.footprint, -0.21, 0, .cement, [0.31, 0.269, 0.201])
    let road = Self.roadHalfExtent
    box([0, Self.roadSurfaceY / 2, 0], [2 * road.x, Self.roadSurfaceY, 2 * road.y],
        .asphalt, [0.082, 0.089, 0.089])
    for side: Float in [-1, 1] {
      // Lower the pavement at side streets. Sample the same bevel and curb cuts as the wheels and feet.
      let knots = Set(
        stride(from: -250, through: 250, by: 2).map(Float.init)
          + CityPlan.avenueCrossings.flatMap { z in [-4, -3.2, 3.2, 4].map { Float(z) + $0 } }
      ).sorted()
      for (lo, hi) in zip(knots, knots.dropFirst()) {
        func corner(_ x: Float, _ z: Float) -> V3 {
          [side * x, QuarterSession.floor(at: [side * x, z]), z]
        }
        let edges: [Float] = [7.54, 7.76, 9.24, 9.46]
        for (x1, x2) in zip(edges, edges.dropFirst()) {
          // West and east kerbs mirror in x, but their top normals must
          // both face up. Keep the exact walking surface and grade cuts.
          let cut = CityPlan.avenueCrossings.contains { lo >= $0-3.2 && hi <= $0+3.2 }
          let material: Finish = cut ? .asphalt : .cement
          let shade: V3 = cut ? [0.082,0.089,0.089] : (x1 == 7.54 ? curb * 1.09 : curb)
          if side > 0 {
            quad(corner(x1, lo), corner(x1, hi), corner(x2, hi), corner(x2, lo),
                 material, shade, paving: !cut)
          } else {
            quad(corner(x2, lo), corner(x2, hi), corner(x1, hi), corner(x1, lo),
                 material, shade, paving: !cut)
          }
        }
      }
    }
    for z in stride(from: -247, through: 247, by: 5) {
      box([0, 0.039, Float(z)], [0.088, 0.006, 2.2], .marking, [0.61, 0.49, 0.21])
    }
    for x in stride(from: -6, through: 6, by: 2) {
      box(
        [layout.goal.x + Float(x), 0.045, layout.goal.y], [0.65, 0.008, 1.8], .marking,
        [0.21, 0.56, 0.46])
    }
    let colors: [V3] = [
      // Sun-faded limewash, muted sea green, terracotta render, cream
      // aggregate and pale yellow distemper. These are linear pigments;
      // variation is architectural, not a different colour per triangle.
      [0.58, 0.476, 0.35], [0.31, 0.45, 0.40], [0.59, 0.325, 0.225],
      [0.57, 0.53, 0.43], [0.62, 0.545, 0.37],
    ]
    let expanded = layout.footprint == CityPlan.bounds
    if expanded { outerDistrict() }
    let coreCount = layout.buildings.count - (expanded ? CityPlan.lots.count + CityPlan.trees.count : 0)
    for (i, b) in layout.buildings.prefix(coreCount).enumerated() {
      if let room = layout.interiors[i],
        !CityInteriors.galleryRooms.contains(where: { $0.coreBuildingIndex == i && $0.interior == room }) {
        if i == QuarterLandmarks.hospital || i == QuarterLandmarks.tickets {
          publicRoom(room, hospital: i == QuarterLandmarks.hospital)
          continue
        }
        teaFront(room)
        reflectedFacades.append(
          ReflectedFacade(
            extent: [b.lower.x, b.lower.y, b.upper.y, 3.96],
            pigmentAndBay: [0.60, 0.52, 0.39, 0]))
        for panel in room.walls {
          let plaster = V3(0.60, 0.52, 0.39)
          if let part = room.streetFacingWalls.firstIndex(of: panel) {
            let bay = VarshaTeaApertures.displayBays(in: room)[part]
            let center = bay.center
            let half = bay.width / 2
            let l = Bounds(panel.lower, [panel.upper.x, center - half])
            let r = Bounds([panel.lower.x, center + half], panel.upper)
            let aperture = Bounds([panel.lower.x, center - half], [panel.upper.x, center + half])
            wall(l, 0, 3.4, .plaster, plaster)
            wall(r, 0, 3.4, .plaster, plaster)
            wall(aperture, 0, VarshaTeaApertures.wallBottom, .plaster, plaster)
            wall(aperture, VarshaTeaApertures.wallTop, 3.4, .plaster, plaster)
          } else {
            wall(panel, 0, 3.4, .plaster, plaster)
          }
        }
        wall(room.doorway, VarshaTeaApertures.doorwayTop, 3.4, .plaster, [0.60, 0.52, 0.39])
        wall(b, 3.4, 3.56, .cement, [0.38, 0.363, 0.317])
        wall(b, 0, 0.037, .shopFloor, [0.30, 0.215, 0.155])
        teaInterior(room)
        if TeaStudy.enabled {
          teaFixtures()
          teaServiceProps()
          teaArchitecture(room)
          serviceTransom(back: room.bounds.upper.x - StreetInterior.wallThickness)
        }
        // The tea shop's warm light hangs above the centre aisle.
        for z: Float in [6.5, 7.5] {
          box([16.25, 3.14, z], [0.024, 0.51, 0.024], .metal, iron)
        }
        box([16.25, 2.86, 7], [0.26, 0.10, 1.36], .metal, [0.28, 0.255, 0.20])
        box([16.25, 2.798, 7], [0.185, 0.034, 1.25], .lampDiffuser, [0.94, 0.81, 0.60])
        // The same low work surface supplies the crouch clearance in QuarterSession.
        wall(
          QuarterSession.shelf, QuarterSession.shelfHeight + 0.038,
          QuarterSession.shelfHeight + 0.114, .wood, [0.31, 0.175, 0.075])
        let stool = TeaResident.stool
        let floor = QuarterSession.floor(at: TeaResident.home)
        let seat = floor + TeaResident.seatHeight
        wall(stool, seat - 0.04, seat, .wood, [0.32, 0.164, 0.072])
        for x in [stool.lower.x + 0.045, stool.upper.x - 0.045] {
          for z in [stool.lower.y + 0.045, stool.upper.y - 0.045] {
            box([x, (seat + floor) / 2, z], [0.042, seat - floor - 0.03, 0.042], .metal, iron)
          }
        }
        for leg in QuarterSession.benchLegs {
          wall(leg, 0.038, QuarterSession.shelfHeight + 0.04, .metal, iron)
        }
        // The two diffusers sit under the packed rear shelf's housings.
        let shelfStrips: [(Float, Float)] = [(3.7, 1.62), (6.68, 2.0)]
        for (z, width) in shelfStrips {
          box([21.51, 2.16, z], [0.034, 0.008, width - 0.042], .lampDiffuser, [0.92, 0.88, 0.74])
        }
        // The fixed urn is in the pack; only the working tap and cup animate here.
        func cylinder(_ center: V3, _ radius: Float, _ height: Float, _ finish: Finish, _ color: V3)
        {
          let top = center + V3(0, height, 0)
          for side in 0..<20 {
            let a = Float(side) * (.pi / 10)
            let b = Float(side + 1) * (.pi / 10)
            let r1 = radius * V3(cos(a), 0, sin(a))
            let r2 = radius * V3(cos(b), 0, sin(b))
            quad(center + r1, top + r1, top + r2, center + r2, finish, color)
            let normal = V3(0, 1, 0)
            batches[finish, default: []] += [top, top + r2, top + r1].map {
              QuarterVertex($0, normal, [$0.x, $0.z], color)
            }
          }
        }
        let spout = QuarterSession.tap
        let cupX: Float = 19.676
        let cupZ = spout.y
        // A tapered, fluted cutting-chai tumbler sits below the working tap.
        cylinder([cupX, 1.005, cupZ], 0.069, 0.008, .metal, [0.27, 0.23, 0.18])
        for i in 0..<24 {
          let a = Float(i) * (.pi / 12)
          let b = Float(i + 1) * (.pi / 12)
          func ring(_ t: Float, _ r: Float, _ y: Float) -> V3 {
            [cupX + r * cos(t), y, cupZ + r * sin(t)]
          }
          let pear: Float = i.isMultiple(of: 2) ? 0.0015 : 0
          let next: Float = i.isMultiple(of: 2) ? 0 : 0.0015
          quad(
            ring(a, 0.031 + pear, 1.014), ring(b, 0.031 + next, 1.014),
            ring(b, 0.046, 1.103), ring(a, 0.046, 1.103), .cupGlass, [0.74, 0.84, 0.78])
          quad(
            ring(a, 0.046, 1.103), ring(b, 0.046, 1.103),
            ring(b, 0.0425, 1.103), ring(a, 0.0425, 1.103), .cupGlass, [0.8, 0.87, 0.83])
        }
        cylinder([cupX, 1.018, cupZ], 0.038, 0.076, .tea, [0.37, 0.148, 0.057])
        cylinder([cupX, 1.018, cupZ], 0.004, 0.103, .stream, [0.43, 0.187, 0.067])
        box([19.706, 1.219, cupZ], [0.031, 0.165, 0.032], .tapLever, [0.25, 0.178, 0.072])
        box([19.674, 1.30, cupZ], [0.092, 0.026, 0.033], .tapLever, [0.25, 0.178, 0.072])
        box(
          [spout.x + 0.043, 1.306, cupZ], [0.044, 0.046, 0.082], .tapLever, [0.126, 0.065, 0.032])
        continue
      }
      let c = (b.lower + b.upper) * 0.5
      let d = b.upper - b.lower
      let galleries = [0, 25].contains(i)
      let galleryRoom = galleries ? layout.interiors[i].flatMap { room in
        CityInteriors.galleryRooms.contains(where: { $0.coreBuildingIndex == i && $0.interior == room }) ? room : nil
      } : nil
      let workshop = [1, 3].contains(i)
      let levels = 2 + (i * 7 % 4)
      let h = Float(levels) * 2.96 + 0.48
      let side: Float = c.x > 0 ? -1 : 1
      let edge = c.x + side * d.x * 0.5
      let tint: V3 =
        galleries
        ? [0.56, 0.388, 0.253] : workshop ? [0.32, 0.416, 0.387] : colors[i % colors.count]
      // Core sits behind a pierced street facade. Glass, sill, frames and
      // the back of the reveal occupy distinct depths.
      if let room = galleryRoom {
        for panel in room.walls {
          wall(panel, 0, 2.96, .plaster, tint)
        }
        wall(room.doorway, 2.30, 2.96, .plaster, tint)
        wall(b, 0, 0.037, .cement, curb)
        wall(b, 2.84, 2.96, .cement, curb)
        box([c.x - side * 0.17, (h + 2.96) / 2, c.y],
            [d.x - 0.34, h - 2.96, d.y], .plaster, tint)
      } else {
        box([c.x - side * 0.17, h / 2, c.y], [d.x - 0.34, h, d.y], .plaster, tint)
      }
      let bays = max(2, min(8, Int(d.y / 2.75)))
      let bay = d.y / Float(bays)
      if galleries || workshop || i == 2 {
        reflectedFacades.append(
          ReflectedFacade(
            extent: [edge, b.lower.y, b.upper.y, h],
            pigmentAndBay: V4(tint, bay)))
      }
      let face = edge - side * 0.12
      for level in 0..<levels {
        let base = Float(level) * 2.96
        if level != 0 || galleryRoom == nil {
          let apronColor = level == 0 ? tint * 0.72 : tint * (level.isMultiple(of: 2) ? 0.95 : 1.04)
          box([face, base + 0.46, c.y], [0.24, 0.92, d.y], .plaster, apronColor)
        }
        box([face, base + 2.64, c.y], [0.24, 0.68, d.y], .plaster, tint)
        if level > 0 && !galleries {
          // A projecting drip edge behind the render separates slab and
          // masonry. It casts real shadow without entering the walking hull.
          box([edge + side * 0.05, base + 0.045, c.y],
              [0.23, 0.09, d.y - 0.10], .cement, curb * 0.83)
        }
        for j in 0..<bays {
          let z = b.lower.y + (Float(j) + 0.5) * bay
          if level == 0, let room = galleryRoom,
             room.doorway.lower.y < z + bay / 2 && room.doorway.upper.y > z - bay / 2 { continue }
          let opening = min(workshop ? 2.06 : 1.68, bay - 0.32)
          let pier = (bay - opening) / 2
          if level != 0 || galleryRoom == nil {
            for sign: Float in [-1, 1] {
              box(
                [face, base + 1.61, z + sign * (bay - pier) * 0.5], [0.24, 1.40, pier], .plaster, tint
              )
            }
          }
          if galleries && level > 0 && j % 2 == 0 {
            for shutter: Float in [-1, 1] {
              let at = z + shutter * (opening / 2 + 0.16)
              box(
                [edge + side * 0.052, base + 1.61, at], [0.09, 1.39, 0.30], .wood,
                [0.185, 0.102, 0.052])
              for slat in 0..<7 {
                box(
                  [edge + side * 0.113, base + 1.01 + Float(slat) * 0.18, at],
                  [0.065, 0.038, 0.27], .wood, [0.278, 0.166, 0.091])
              }
            }
          }
          // Ground-floor panes sit visibly outside the collision-matched wall.
          let glassX = edge - side * 0.31 + (level == 0 && galleryRoom != nil ? side * 0.36 : 0)
          if galleries && level > 0 {
            apartmentPane(center: [glassX + side * 0.0175, base + 1.61, z], outward: [side, 0, 0],
                          width: opening, height: 1.40, sill: 0.91, bay: bay, storey: 2.96,
                          building: i, floor: level, column: j)
          } else {
            box([glassX, base + 1.61, z], [0.035, 1.40, opening], .window, [0.16, 0.23, 0.24])
          }
          box([glassX + side * 0.033, base + 1.61, z], [0.045, 1.40, 0.041], .metal, iron)
          box([glassX + side * 0.03, base + 1.96, z], [0.045, 0.035, opening], .metal, iron)
          box([edge + side * 0.055, base + 0.91, z], [0.34, 0.09, opening + 0.16], .cement, curb)
          if (i + j) % 3 == 0 {
            box([edge + side * 0.20, base + 2.36, z], [0.60, 0.12, opening + 0.25], .cement, curb)
          }
        }
      }
      if galleries {
        for level in 1..<levels { gallery(b, streetEdge: edge, side: side, level: level) }
      } else if workshop {
        // A pressed-metal canopy slopes to a folded outer drip; the shadow falls across the shutter.
        let a = edge + side * 0.06
        let e = edge + side * 0.86
        let start = c.y - d.y * 0.38
        let end = c.y + d.y * 0.38
        quad(
          [a, 2.84, start], [a, 2.84, end], [e, 2.66, end], [e, 2.66, start], .metal,
          [0.248, 0.279, 0.247])
        box([e, 2.61, c.y], [0.075, 0.12, end - start], .painted, [0.216, 0.248, 0.217])
        for j in 0...Int((end - start) / 0.48) {
          let at = start + Float(j) * 0.48
          quad(
            [a, 2.855, at], [a, 2.855, at + 0.028], [e, 2.675, at + 0.028], [e, 2.675, at], .metal,
            [0.40, 0.423, 0.38])
        }
      }
      // Stairwell openings and slim rain hoods break up the blank end elevations at lane mouths.
      for end: Float in [-1, 1] {
        let z = c.y + end * d.y / 2
        let x = c.x + side * d.x * 0.22
        for floor in 0..<levels {
          let y = Float(floor) * 2.96 + 2.06
          box([x, y, z + end * 0.017], [1.65, 0.86, 0.05], .metal, iron)
          box([x, y, z + end * 0.054], [1.49, 0.72, 0.044], .window, [0.11, 0.167, 0.177])
          for offset: Float in [-0.48, 0, 0.48] {
            box([x + offset, y, z + end * 0.083], [0.045, 0.72, 0.04], .metal, iron)
          }
          box([x, y + 0.50, z + end * 0.17], [1.91, 0.105, 0.40], .cement, curb)
          if floor > 0 && d.x > 6 && (i + floor) % 3 != 1 {
            // Service windows/shutters on the quieter return elevation,
            // offset from the existing stairwell and kept above door height.
            let serviceX = c.x - side * d.x * 0.23
            let casing = tint * 0.71
            box([serviceX, y - 0.22, z + end * 0.018],
                [1.42, 1.32, 0.055], .plaster, casing)
            box([serviceX, y - 0.22, z + end * 0.064],
                [1.22, 1.12, 0.042], .window, [0.095, 0.14, 0.155])
            box([serviceX, y - 0.81, z + end * 0.105],
                [1.59, 0.09, 0.23], .cement, curb)
            box([serviceX, y - 0.22, z + end * 0.092],
                [0.048, 1.12, 0.04], .metal, iron)
          }
        }
      }
      // Raised parapet, weather cap, drain downpipe, roof tank and shop shutter.
      box([c.x, h + 0.12, c.y], [d.x + 0.16, 0.24, d.y + 0.16], .cement, curb)
      box([face, h + 0.32, c.y], [0.25, 0.45, d.y + 0.08], .plaster, tint)
      box([edge + side * 0.086, h * 0.5, b.lower.y + 0.23], [0.095, h, 0.095], .metal, iron)
      if galleryRoom == nil {
        let shopZ = c.y - bay * 0.42
        box([edge + side * 0.055, 1.10, shopZ], [0.14, 2.20, 1.49], .metal, [0.164, 0.205, 0.192])
        for slat in 0..<16 {
          box(
            [edge + side * 0.14, 0.11 + Float(slat) * 0.134, shopZ], [0.04, 0.024, 1.45], .painted,
            [0.23, 0.259, 0.236])
        }
      }
      if i % 2 == 0 {
        box([c.x, h + 0.80, c.y - 1.5], [2.1, 1.36, 1.74], .painted, [0.135, 0.168, 0.152])
        box([c.x, h + 1.51, c.y - 1.5], [2.2, 0.095, 1.84], .metal, iron)
      }
    }
    // The authored facade kit is collision-free and its exact-layout guard
    // keeps the old fixture unchanged. Use it in regular Varsha play too,
    // rather than requiring a separate realism command-line study.
    districtFacades(layout)
    ordinaryStreetSurfaces(layout)
    parkedVehicles()
    for z in Self.lampStations {
      for side: Float in [-1, 1] {
        box([side * 8.92, 2.45, Float(z)], [0.105, 4.54, 0.105], .metal, iron)
        box([side * 8.54, 4.68, Float(z)], [0.84, 0.105, 0.09], .metal, iron)
        box([side * 8.11, 4.62, Float(z)], [0.45, 0.105, 0.235], .streetLamp, [0.63, 0.61, 0.49])
      }
    }
  }
}
