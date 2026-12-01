import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class KesarRoadSurfaceTests: XCTestCase {
  func testWornRoadEndsOnAnUnbrokenElevatedGravelSurface() throws {
    let end = try XCTUnwrap(RegionalAtlas.road.last)
    let previous = RegionalAtlas.road[RegionalAtlas.road.count-2]
    let target = SIMD2(end.x,end.z)
    let axis = simd_normalize(target-SIMD2(previous.x,previous.z))
    let sector = try XCTUnwrap(RegionalAtlas.nearby(target).first {
      let p = target-$0.lower
      return p.x >= 0 && p.x < RegionalAtlas.sectorSize && p.y >= 0 && p.y < RegionalAtlas.sectorSize
    })
    let kit = QuarterStreetscape(region: sector)
    let roadVertices = try XCTUnwrap(kit.batches[.asphalt])
    let asphalt = roadVertices.filter {
      simd_distance(SIMD2($0.p.x,$0.p.z),target)<18
    }
    let gravel = try XCTUnwrap(kit.batches[.regionalGround]).filter {
      $0.tint.x == 0.30 && $0.tint.y == 0.28 && $0.tint.z == 0.24
    }
    XCTAssertFalse(asphalt.isEmpty)
    XCTAssertGreaterThanOrEqual(gravel.count, 12)
    for vertex in asphalt + gravel {
      XCTAssertTrue(vertex.p.x.isFinite && vertex.p.y.isFinite && vertex.p.z.isFinite)
      XCTAssertTrue(vertex.n.x.isFinite && vertex.n.y.isFinite && vertex.n.z.isFinite)
      XCTAssertEqual(simd_length(SIMD3(vertex.n.x,vertex.n.y,vertex.n.z)),1,accuracy:0.0001)
      XCTAssertEqual(vertex.p.y,RegionalAtlas.carriageway(SIMD2(vertex.p.x,vertex.p.z)).height+0.061,
                     accuracy:0.02)
    }
    let endDistances = asphalt.map { -simd_dot(SIMD2($0.p.x,$0.p.z)-target,axis) }
    XCTAssertGreaterThan(try XCTUnwrap(endDistances.min()),3)
    XCTAssertGreaterThan(try XCTUnwrap(endDistances.max())-XCTUnwrap(endDistances.min()),4)
    XCTAssertTrue(gravel.contains { simd_distance(SIMD2($0.p.x,$0.p.z),target)<6 })

    func faces(_ vertices: [QuarterVertex]) -> [[SIMD2<Float>]] {
      stride(from: 0,to: vertices.count,by: 3).map { start in
        vertices[start..<start+3].map { SIMD2($0.p.x,$0.p.z) }
      }.filter { face in face.contains { simd_distance($0,target)<20 } }
    }
    let surface = faces(roadVertices) + faces(gravel)
    func area(_ a: SIMD2<Float>,_ b: SIMD2<Float>) -> Float { a.x*b.y-a.y*b.x }
    let across = SIMD2(-axis.y,axis.x)
    for metres in 1...14 {
      for side in -4...4 {
        let p = target-axis*(Float(metres)+0.137)+across*(Float(side)+0.13)
        let covered = surface.filter { face in
          let signs = (0..<3).map { index in
            area(face[(index+1)%3]-face[index],p-face[index])
          }
          return signs.allSatisfy { $0 >= 0 } || signs.allSatisfy { $0 <= 0 }
        }
        XCTAssertEqual(covered.count,1,"Road coverage at \(metres) m, side \(side)")
      }
    }

    // Neighboring ordinary and worn ribbon sections must share their edge
    // vertices while the elevation correction eases in upstream.
    let before = RegionalAtlas.road[RegionalAtlas.road.count-3]
    let prior = simd_normalize(SIMD2(previous.x-before.x,previous.z-before.z))
    let tangent = simd_normalize(prior+axis)
    let startShoulder = SIMD2(-tangent.y,tangent.x)/max(0.4,simd_dot(tangent,axis))
    let endShoulder = SIMD2(-axis.y,axis.x)
    let start = SIMD2(previous.x,previous.z)
    let sections = Int(ceil(simd_distance(start,target)/6))
    for boundary in (sections-6)...(sections-3) {
      let t = Float(boundary)/Float(sections)
      let shoulder = startShoulder+(endShoulder-startShoulder)*t
      for side: Float in [-5.5,5.5] {
        let point = start+(target-start)*t+shoulder*side
        let heights = roadVertices.filter {
          simd_distance_squared(SIMD2($0.p.x,$0.p.z),point)<0.000001
        }.map { $0.p.y }
        XCTAssertGreaterThanOrEqual(heights.count,2)
        if let low = heights.min(), let high = heights.max() {
          XCTAssertEqual(low,high,accuracy:0.00001)
        }
      }
    }
  }
}
