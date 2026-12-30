import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalTerrainTests: XCTestCase {
  func testMountainTileSeamReturn() throws {
    func build(_ sector: RegionalAtlas.Sector, step: Int, corrupt: Bool = false) throws -> HeightfieldTile {
      let count = 200 / step
      let lower = sector.lower
      let origin = try XCTUnwrap(WorldPosition(meters: [Double(lower.x), 0, Double(lower.y)]))
      var heights = [Float]()
      for z in -1...(count+1) {
        for x in -1...(count+1) {
          let point = lower + SIMD2<Float>(Float(x*step), Float(z*step))
          let mismatch: Float = corrupt && x == 0 && z == 17 ? 1 : 0
          heights.append(RegionalAtlas.meshGround(point) + mismatch)
        }
      }
      return try XCTUnwrap(HeightfieldTile(origin: origin, cellsX: count, cellsZ: count,
        spacing: .init(repeating: Float(step)), haloHeights: heights))
    }
    let west = try build(.init(24,4), step: 5)
    let invalid = try build(.init(25,4), step: 10, corrupt: true)
    XCTAssertNil(west.transitioning(edge: .east, toCoarser: invalid))
    let east = try build(.init(25,4), step: 10)
    let joined = try XCTUnwrap(west.transitioning(edge: .east, toCoarser: east))
    let tiles = [joined, east]
    let meshes = try tiles.map { try XCTUnwrap($0.mesh(linearColor: [0.24,0.30,0.15])) }

    // Independently intersect vertical rays with the render index buffers.
    func height(_ mesh: SceneMesh, _ x: Double, _ z: Double) -> Double? {
      func point(_ i: Int) -> SIMD3<Double> {
        SIMD3<Double>(mesh.vertices[Int(mesh.indices[i])].position)
      }
      for i in stride(from: 0, to: mesh.indices.count, by: 3) {
        let a = point(i), b = point(i+1) - a, c = point(i+2) - a
        let det = b.x*c.z - b.z*c.x
        guard abs(det) > 0.000001 else { continue }
        let u = ((x-a.x)*c.z - (z-a.z)*c.x)/det
        let v = (b.x*(z-a.z) - b.z*(x-a.x))/det
        if u >= 0 && v >= 0 && u+v <= 1 { return a.y + u*b.y + v*c.y }
      }
      return nil
    }
    var worst = 0.0
    for row in 0...40 {
      let z = Double(row*5)
      let reference = Double(RegionalAtlas.meshGround([2000, Float(z)-2200]))
      for i in tiles.indices {
        let x: Double = i == 0 ? 200 : 0
        let surface = try XCTUnwrap(tiles[i].surface(localX: x, localZ: z))
        let rendered = try XCTUnwrap(height(meshes[i], x, z))
        worst = max(worst, abs(surface.localHeight-reference), abs(rendered-reference))
      }
    }
    for direction in [1,-1] {
      for step in -20...20 {
        let x = Float(2000 + direction*step)
        let p = SIMD2<Float>(x,-2030)
        let i = x < 2000 ? 0 : 1
        let local = Double(x) - tiles[i].origin.meters.x
        let hit = try XCTUnwrap(tiles[i].surface(localX: local, localZ: 170))
        let rendered = try XCTUnwrap(height(meshes[i], local, 170))
        let floor = Double(QuarterSession.floor(at: p))
        XCTAssertTrue(RegionalAtlas.passable(p, radius: 0.25), "Blocked at x=\(x)")
        worst = max(worst, abs(hit.localHeight-floor), abs(rendered-floor))
      }
    }
    XCTAssertLessThanOrEqual(worst, 0.003)
    print("Mountain seam", 41, "visits", 82, "worst metres", worst)
  }

  func testMountainMeshMatchesCollisionAndSharesBoundaryAttributes() throws {
    let sectors = [RegionalAtlas.Sector(24, 4), RegionalAtlas.Sector(25, 4)]
    var attributes = [[SIMD2<Int>: [QuarterVertex]]]()
    var colors = Set<SIMD3<Float>>()
    for sector in sectors {
      var kit = QuarterStreetscape()
      kit.appendTerrain(sector)
      let mesh = try XCTUnwrap(kit.batches[.regionalGround])
      XCTAssertGreaterThan(mesh.count, 0)
      XCTAssertLessThanOrEqual(mesh.count, 2400)
      XCTAssertEqual(mesh.count % 3, 0)
      var vertices: [SIMD2<Int>: [QuarterVertex]] = [:]
      for vertex in mesh {
        let point = SIMD2(vertex.p.x, vertex.p.z)
        XCTAssertEqual(vertex.p.y, RegionalAtlas.ground(point), accuracy: 0.001)
        let normal = SIMD3(vertex.n.x, vertex.n.y, vertex.n.z)
        XCTAssertEqual(simd_length(normal), 1, accuracy: 0.0001)
        XCTAssertGreaterThan(normal.y, 0)
        vertices[SIMD2(Int(point.x), Int(point.y)), default: []].append(vertex)
        colors.insert(SIMD3(vertex.tint.x, vertex.tint.y, vertex.tint.z))
      }
      for triangle in stride(from: 0, to: mesh.count, by: 3) {
        let a = mesh[triangle].p, b = mesh[triangle + 1].p, c = mesh[triangle + 2].p
        let midpoint = (a + b + c) / 3
        XCTAssertEqual(midpoint.y, RegionalAtlas.meshGround([midpoint.x, midpoint.z]), accuracy: 0.003)
      }
      // Both triangles in every regular terrain cell duplicate the diagonal vertices.
      let shared = vertices.values.filter { $0.count > 1 }
      XCTAssertGreaterThan(shared.count, 0)
      for group in shared {
        let first = try XCTUnwrap(group.first)
        for vertex in group.dropFirst() {
          XCTAssertEqual(simd_distance(first.n, vertex.n), 0, accuracy: 0.0001)
          XCTAssertEqual(simd_distance(first.tint, vertex.tint), 0, accuracy: 0.0001)
        }
      }
      attributes.append(vertices)
    }
    let boundary = Set(attributes[0].keys).intersection(attributes[1].keys)
    XCTAssertGreaterThanOrEqual(boundary.count, 21)
    for point in boundary {
      let a = try XCTUnwrap(attributes[0][point]?.first)
      let b = try XCTUnwrap(attributes[1][point]?.first)
      XCTAssertEqual(simd_distance(a.p, b.p), 0, accuracy: 0.0001)
      XCTAssertEqual(simd_distance(a.n, b.n), 0, accuracy: 0.0001)
      XCTAssertEqual(simd_distance(a.tint, b.tint), 0, accuracy: 0.0001)
    }
    XCTAssertGreaterThan(colors.count, 5)
  }

  func testStandardBackdropJoinsEverySectorAndUsesTheExistingWaterLevel() throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard world only") }
    let kit = QuarterStreetscape.regionalBackdrop(terrainOnly:true)
    XCTAssertEqual(kit.batches.count,1)
    let vertices = try XCTUnwrap(kit.batches[.distantLand])
    XCTAssertLessThanOrEqual(vertices.count,400_000)
    var edges = Set<SIMD2<Float>>(), water = 0, crease = false
    var area: Double = 0
    for i in stride(from:0,to:vertices.count,by:3) where vertices[i].uv.x >= 0 {
      let a = vertices[i].p, b = vertices[i+1].p-a, c = vertices[i+2].p-a
      area += Double(b.z*c.x-b.x*c.z)/2
    }
    XCTAssertEqual(area,24_000_000,accuracy:0.001)
    var cells = Set<SIMD2<Float>>()
    for i in stride(from:0,to:vertices.count,by:3) {
      let tag = SIMD2(vertices[i].uv.z,vertices[i].uv.w)
      cells.insert(tag)
      for v in vertices[i..<(i+3)] {
        XCTAssertEqual(SIMD2(v.uv.z,v.uv.w),tag)
        XCTAssertLessThanOrEqual(abs(v.p.x-tag.x),100)
        XCTAssertLessThanOrEqual(abs(v.p.z-tag.y),100)
      }
    }
    XCTAssertEqual(cells.count,600)
    for v in vertices {
      let p = SIMD2(v.p.x,v.p.z)
      if v.uv.x < 0 {
        water += 1
        if p == SIMD2<Float>(-1400,-260) {
          XCTAssertEqual(v.p.y,-4)
          crease = true
        }
        XCTAssertEqual(v.p.y,RegionalAtlas.waterLevel(p))
        XCTAssertEqual(v.uv.y,v.p.y-RegionalAtlas.ground(p),accuracy:0.001)
      } else if (Int(p.x)%200 == 0 || Int(p.y)%200 == 0) && edges.insert(p).inserted {
        XCTAssertEqual(v.p.y,RegionalAtlas.meshGround(p),accuracy:0.001)
      }
    }
    XCTAssertGreaterThan(water,0)
    // A water vertex can be correct while its triangle spans the estuary
    // crease and leaves an open vertical slit against the next sector.
    for i in stride(from:0,to:vertices.count,by:3) where vertices[i].uv.x < 0 {
      let a = vertices[i].p, b = vertices[i+1].p, c = vertices[i+2].p
      XCTAssertFalse(min(a.z,b.z,c.z) < -260 && max(a.z,b.z,c.z) > -260)
    }
    XCTAssertTrue(crease)
    XCTAssertEqual(edges.count,31*401+21*601-31*21)
    print("Standard horizon",vertices.count,"vertices",water,"water",edges.count,"edge samples")
  }

  func testHorizonHasBoundedGroundedTriangles() throws {
    let vertices = try XCTUnwrap(QuarterStreetscape.regionalHorizon().batches[.distantLand])
    XCTAssertGreaterThan(vertices.count, 0)
    XCTAssertLessThanOrEqual(vertices.count, 30240)
    XCTAssertEqual(vertices.count % 3, 0)
    for vertex in vertices {
      let point = SIMD2(vertex.p.x, vertex.p.z)
      XCTAssertEqual(vertex.p.y, RegionalAtlas.ground(point) - 135, accuracy: 0.001)
      let normal = SIMD3(vertex.n.x, vertex.n.y, vertex.n.z)
      XCTAssertEqual(simd_length(normal), 1, accuracy: 0.0001)
      XCTAssertGreaterThan(normal.y, 0)
    }
  }

  func testStandardOpenWaterUsesMeasuredDepthOutsideThePort() throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard coast") }
    for x in [2,11,20,28] {
      var coast = QuarterStreetscape()
      coast.appendTerrain(RegionalAtlas.Sector(x,19))
      let water = try XCTUnwrap(coast.batches[.harbourWater])
      XCTAssertNil(coast.batches[.window])
      for vertex in water {
        let p = SIMD2(vertex.p.x,vertex.p.z)
        XCTAssertEqual(vertex.p.y,RegionalAtlas.waterLevel(p))
        XCTAssertEqual(vertex.uv.y,vertex.p.y-RegionalAtlas.ground(p),accuracy:0.0001)
      }
    }
  }

  func testPortWaterCarriesConsistentDepthOverTheSubmergedShelf() throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard harbour") }
    var depths = [SIMD2<Float>:Float]()
    for sector in [RegionalAtlas.Sector(25,17),.init(26,17),.init(25,18)] {
      var kit = QuarterStreetscape()
      kit.appendTerrain(sector)
      for v in try XCTUnwrap(kit.batches[.harbourWater]) {
        let p = SIMD2(v.p.x,v.p.z)
        if let previous = depths[p] { XCTAssertEqual(previous,v.uv.y) }
        depths[p] = v.uv.y
        XCTAssertEqual(v.p.y,RegionalAtlas.waterLevel(p))
        if p.y > 440 {
          XCTAssertEqual(v.uv.y,v.p.y-RegionalAtlas.ground(p),accuracy:0.0001)
        }
      }
    }
    XCTAssertEqual(depths[[2200,440]],0.65)
    XCTAssertGreaterThan(try XCTUnwrap(depths[[2200,470]]),3)
  }

  func testQuayDeckKeepsFlatHardNormals() throws {
    for (sector, expectedCount) in [(RegionalAtlas.Sector(25, 17), 216),
                                    (RegionalAtlas.Sector(26, 17), 72)] {
      var kit = QuarterStreetscape()
      kit.appendTerrain(sector)
      let vertices = try XCTUnwrap(kit.batches[.quaySlab])
      XCTAssertEqual(vertices.count, expectedCount)
      for vertex in vertices {
        XCTAssertEqual(vertex.p.y, RegionalAtlas.berthDeck, accuracy: 0.001)
        XCTAssertEqual(vertex.n.x, 0, accuracy: 0.0001)
        XCTAssertEqual(vertex.n.y, 1, accuracy: 0.0001)
        XCTAssertEqual(vertex.n.z, 0, accuracy: 0.0001)
      }
    }
  }
}
