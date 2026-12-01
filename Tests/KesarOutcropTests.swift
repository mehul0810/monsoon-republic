import AegisAssets
import MonsoonAssets
@testable import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class KesarOutcropTests: XCTestCase {
  func testOutcropBearingUsesActualScanVertices() throws {
    let meshes = try ["kesar-rock-a", "kesar-rock-b"].map {
      try StaticMeshPack.read(from: DistrictDecoration.quarterResource($0, extension: "agmesh"))
    }
    for (index, rock) in KesarOutcrop.instances.enumerated() {
      let mesh = meshes[rock.variant == .a ? 0 : 1]
      var below = 0, above = 0, near = [SIMD2<Float>]()
      var minimum = Float.greatestFiniteMagnitude, maximum = -Float.greatestFiniteMagnitude
      var positions = [SIMD2<Float>](), heights = [Float]()
      for vertex in mesh.vertices {
        let offset = rock.orientation.act(vertex.position * rock.scale)
        let point = rock.center + SIMD2(offset.x, offset.z)
        let height = rock.baseY + offset.y - RegionalAtlas.meshGround(point)
        minimum = min(minimum, height)
        maximum = max(maximum, height)
        positions.append(point)
        heights.append(height)
        if height < 0 { below += 1 } else { above += 1 }
        if abs(height) <= 0.12 * rock.scale { near.append(point) }
      }
      let spanX = (near.map(\.x).max() ?? 0) - (near.map(\.x).min() ?? 0)
      let spanZ = (near.map(\.y).max() ?? 0) - (near.map(\.y).min() ?? 0)
      var contacts = [SIMD2<Float>]()
      var crossingTriangles = 0
      for start in stride(from: 0, to: mesh.indices.count, by: 3) {
        let indices = (0..<3).map { Int(mesh.indices[start + $0]) }
        if indices.contains(where: { heights[$0] < 0 }) && indices.contains(where: { heights[$0] > 0 }) {
          crossingTriangles += 1
          for edge in 0..<3 {
            let a = indices[edge], b = indices[(edge + 1) % 3]
            if heights[a] * heights[b] < 0 {
              let fraction = heights[a] / (heights[a] - heights[b])
              contacts.append(positions[a] + (positions[b] - positions[a]) * fraction)
            }
          }
        }
      }
      let contactX = (contacts.map(\.x).max() ?? 0) - (contacts.map(\.x).min() ?? 0)
      let contactZ = (contacts.map(\.y).max() ?? 0) - (contacts.map(\.y).min() ?? 0)
      print("BEARING", index, "scale", rock.scale, "below", below, "above", above,
            "near", near.count, "span", spanX, spanZ, "range", minimum, maximum,
            "crossing triangles", crossingTriangles, "contact span", contactX, contactZ)
      XCTAssertGreaterThan(below, 0, "rock \(index) must meet the terrain")
      XCTAssertGreaterThan(above, 0, "rock \(index) must remain exposed")
      XCTAssertGreaterThanOrEqual(crossingTriangles, 8, "rock \(index) needs a meaningful contact boundary")
      XCTAssertGreaterThan(simd_length(SIMD2(contactX, contactZ)), 0.5 * rock.scale,
                           "rock \(index) needs contact across its base")
    }
  }
  func testAuthoredMeshesFitFootprintsAndCameraBounds() throws {
    XCTAssertEqual(KesarOutcrop.instances.count, 14)
    let meshes = try ["kesar-rock-a", "kesar-rock-b"].map {
      try StaticMeshPack.read(from: DistrictDecoration.quarterResource($0, extension: "agmesh"))
    }
    for rock in KesarOutcrop.instances {
      let mesh = meshes[rock.variant == .a ? 0 : 1]
      let cell = (rock.center - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
      XCTAssertEqual(rock.sector, RegionalAtlas.Sector(Int(floor(cell.x)), Int(floor(cell.y))))
      for vertex in mesh.vertices {
        let p = vertex.position
        let offset = rock.orientation.act(p * rock.scale)
        let horizontal = rock.center + SIMD2(offset.x, offset.z)
        if p.y <= 0.70 {
          XCTAssertLessThanOrEqual(rock.signedDistance(horizontal), 0.003 * rock.scale)
        }
        let world = SIMD3(horizontal.x, rock.baseY + offset.y, horizontal.y)
        for axis in 0..<3 {
          XCTAssertGreaterThanOrEqual(world[axis], rock.cameraLower[axis] - 0.001)
          XCTAssertLessThanOrEqual(world[axis], rock.cameraUpper[axis] + 0.001)
        }
      }
      let extent: SIMD2<Float> = rock.variant == .a ? [0.64037, 0.91532] : [1.25826, 0.61215]
      let height: Float = rock.variant == .a ? 0.99807 : 0.87452
      let top = rock.orientation.act(SIMD3<Float>(0, height * rock.scale, 0))
      XCTAssertGreaterThan(rock.baseY + top.y - RegionalAtlas.meshGround(rock.center + [top.x, top.z]),
                           0.25 * rock.scale, "rock should remain visibly above its local ground")
      for a: Float in [-1, 0, 1] { for b: Float in [-1, 0, 1] {
        let offset = rock.orientation.act(SIMD3(a * extent.x, 0, b * extent.y) * rock.scale)
        let point = rock.center + SIMD2(offset.x, offset.z)
        XCTAssertLessThan(rock.baseY + offset.y, RegionalAtlas.meshGround(point))
      }}
    }
  }

  func testFootprintAndWholeCarCollision() throws {
    let rock = try XCTUnwrap(KesarOutcrop.instances.first)
    let far = rock.center + SIMD2<Float>(12, 0)
    XCTAssertTrue(rock.blocksWalk(from: far, to: rock.center, radius: 0.28))
    XCTAssertFalse(rock.blocksWalk(from: far, to: far + [1, 0], radius: 0.28))
    let escapeDirections: [SIMD2<Float>] = [[1,0],[-1,0],[0,1],[0,-1]]
    let escape = try XCTUnwrap(escapeDirections.first {
      rock.signedDistance(rock.center + $0 * 0.05) > rock.signedDistance(rock.center) + 0.0001
    })
    XCTAssertFalse(rock.blocksWalk(from: rock.center, to: rock.center + escape * 0.05, radius: 0.28))

    let forward = SIMD2<Float>(0, -1), side = SIMD2<Float>(1, 0)
    // The rock lies inside the car footprint while all four corners remain outside it.
    for a: Float in [-1, 1] { for b: Float in [-1, 1] {
      let corner = rock.center + side * (a * 0.9) + forward * (b * 2.18)
      XCTAssertGreaterThan(rock.signedDistance(corner), 0)
    }}
    XCTAssertTrue(rock.blocksCar(center: rock.center, forward: forward, halfWidth: 0.9, halfLength: 2.18))
    XCTAssertFalse(rock.blocksCar(center: far, forward: forward, halfWidth: 0.9, halfLength: 2.18))
  }

  func testRoadArrivalAndGuideErrandStayClear() throws {
    let end = try XCTUnwrap(RegionalAtlas.road.last)
    let prev = RegionalAtlas.road[RegionalAtlas.road.count - 2]
    let target = SIMD2(end.x, end.z)
    let forward = simd_normalize(target - SIMD2(prev.x, prev.z))
    for i in 0...25 {
      let point = target - forward * Float(i * 2)
      XCTAssertFalse(KesarOutcrop.blocksCar(center: point, forward: forward, halfWidth: 0.9, halfLength: 2.18))
    }
    let guide = try XCTUnwrap(RegionalResident.roster.first { $0.name == "Omar" })
    for i in 0..<120 {
      let point = guide.scheduled(Float(i)).position
      XCTAssertFalse(KesarOutcrop.blocksWalk(from: point + [10, 0], to: point, radius: 0.3))
    }
    var visited = Set<String>()
    try RegionalSurvey.drive(DistrictLayout.loadRegion()) { _, name in visited.insert(name) }
    XCTAssertTrue(visited.contains("kesar-pass"))
    XCTAssertTrue(visited.contains("pass-on-foot"))
  }
}
