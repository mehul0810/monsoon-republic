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
    let ground = try XCTUnwrap(kit.batches[.regionalGround])
    let gravel = stride(from:0,to:ground.count,by:3).flatMap { index -> [QuarterVertex] in
      let triangle=Array(ground[index..<index+3])
      return triangle.allSatisfy { vertex in
        let p=SIMD2(vertex.p.x,vertex.p.z), road=RegionalAtlas.carriageway(p)
        return road.distance <= 5.501 && simd_distance(p,target)<20
          && abs(vertex.p.y-road.height-0.061)<0.02
      } ? triangle : []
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

  func testCapAndShoulderCoverTheCollisionSurfaceWithMatchingNormals() throws {
    let end=try XCTUnwrap(RegionalAtlas.road.last)
    let previous=RegionalAtlas.road[RegionalAtlas.road.count-2]
    let center=SIMD2(end.x,end.z), axis=simd_normalize(center-SIMD2(previous.x,previous.z))
    let side=SIMD2(-axis.y,axis.x)
    let nearby=RegionalAtlas.nearby(center)
    let sector=try XCTUnwrap(nearby.first { center.x >= $0.lower.x && center.x < $0.lower.x+RegionalAtlas.sectorSize
      && center.y >= $0.lower.y && center.y < $0.lower.y+RegionalAtlas.sectorSize })
    let vertices=try XCTUnwrap(QuarterStreetscape(region:sector).batches[.regionalGround])
    let faces=stride(from:0,to:vertices.count,by:3).compactMap { index -> [QuarterVertex]? in
      let triangle=Array(vertices[index..<index+3])
      return triangle.allSatisfy { vertex in
        let p=SIMD2(vertex.p.x,vertex.p.z)
        return simd_distance(p,center)<7.401 && abs(vertex.p.y-RegionalAtlas.surface(p))<0.02
      } ? triangle : nil
    }
    XCTAssertGreaterThanOrEqual(faces.count,96)
    for face in faces {
      let a=V3(face[0].p.x,face[0].p.y,face[0].p.z)
      let b=V3(face[1].p.x,face[1].p.y,face[1].p.z)
      let c=V3(face[2].p.x,face[2].p.y,face[2].p.z)
      XCTAssertGreaterThan(simd_cross(b-a,c-a).y,0)
    }
    var normals: [V3:V3] = [:]
    for vertex in faces.flatMap({ $0 }) {
      let p=V3(vertex.p.x,vertex.p.y,vertex.p.z), n=V3(vertex.n.x,vertex.n.y,vertex.n.z)
      if let previous=normals[p] { XCTAssertEqual(simd_distance(previous,n),0,accuracy:0.00001) }
      else { normals[p]=n }
    }
    func cross(_ a:SIMD2<Float>,_ b:SIMD2<Float>) -> Float { a.x*b.y-a.y*b.x }
    var maximumError:Float=0
    for radius:Float in [1,3,5,6,6.8] {
      for j in 0..<32 {
        let angle = -Float.pi/2 + Float.pi*(Float(j)+0.5)/32
        let p=center+(axis*cos(angle)+side*sin(angle))*radius
        let matches=faces.compactMap { face -> Float? in
          let points=face.map { SIMD2($0.p.x,$0.p.z) }
          let total=cross(points[1]-points[0],points[2]-points[0])
          guard abs(total)>0.000001 else { return nil }
          let a=cross(points[1]-p,points[2]-p)/total
          let b=cross(points[2]-p,points[0]-p)/total
          let c=1-a-b
          guard min(a,b,c) >= -0.0001 else { return nil }
          return a*face[0].p.y+b*face[1].p.y+c*face[2].p.y
        }
        XCTAssertEqual(matches.count,1,"cap coverage radius \(radius) angle \(j)")
        if let height=matches.first {
          maximumError=max(maximumError,abs(height-RegionalAtlas.surface(p)))
        }
      }
    }
    print("Kesar cap and shoulder maximum sampled height error: \(maximumError) m")
    XCTAssertLessThan(maximumError,0.02)
    for other in nearby where other != sector {
      let otherVertices=QuarterStreetscape(region:other).batches[.regionalGround] ?? []
      XCTAssertFalse(otherVertices.contains { simd_distance(SIMD2($0.p.x,$0.p.z),center)<1 })
    }
  }
}
