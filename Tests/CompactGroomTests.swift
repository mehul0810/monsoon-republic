import AegisCore
import MonsoonAssets
import XCTest
import simd
@testable import MonsoonApplication

final class CompactGroomTests: XCTestCase {
  func testTwelveOriginalHairlinesStayAttachedWithoutInvertingLocksOrMovingTheBraid() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    XCTAssertEqual(cast.actors.count,12)
    XCTAssertNil(CompactGroom([]))
    for (name,actor) in cast.actors {
      let original = actor.parts.map(\.binding)
      let bindings = CompactGarment.fitted(original,compact:actor.skin=="kavya-photo") ?? original
      let groom = try XCTUnwrap(CompactGroom(bindings),name)
      XCTAssertTrue((79...88).contains(groom.roots))
      XCTAssertTrue((550...600).contains(groom.lockCount))
      XCTAssertNil(groom.hairline.distance(at:.zero))
      XCTAssertGreaterThan(groom.samples.values.filter { $0.root < 0.75 }.count,200)
      var lifted = Set<V3>()
      var braid = 0, moved = 0, inversions = 0
      var shortest: Float = 1, adjustment: Float = 0
      for binding in bindings {
        let mesh = binding.mesh
        for s in mesh.submeshes where s.material.rawValue == 2 {
          for i in stride(from:s.indexRange.lowerBound,to:s.indexRange.upperBound,by:3) {
            let v = (0..<3).map { mesh.vertices[Int(mesh.indices[i+$0])] }
            let p = v.map(\.position)
            let adjusted = v.map { groom.samples[$0.position]?.vertex ?? $0 }
            let q = adjusted.map(\.position)
            // A short lock can also have one corner at UV zero.
            if v.allSatisfy({ $0.uv == .zero }) {
              for j in 0..<3 {
                let sample = try XCTUnwrap(groom.samples[p[j]])
                let delta = q[j]-p[j]
                if sample.root <= 0.2 { XCTAssertEqual(delta,.zero) }
                XCTAssertLessThanOrEqual(simd_length(delta),0.001601)
                if simd_length(delta)>0.001 {
                  XCTAssertGreaterThan(simd_dot(delta,sample.vertex.normal),0)
                  lifted.insert(p[j])
                }
              }
            }
            for j in 0..<3 {
              if p[j].y < 1.49 {
                braid += 1
                XCTAssertEqual(p[j],q[j],name)
              }
              if p[j] != q[j] {
                moved += 1
                adjustment = max(adjustment,simd_distance(p[j],q[j]))
                XCTAssertEqual(v[j].uv,adjusted[j].uv)
                XCTAssertEqual(simd_length(adjusted[j].normal),1,accuracy:0.0001)
              }
            }
            let a = simd_cross(p[1]-p[0],p[2]-p[0]), b = simd_cross(q[1]-q[0],q[2]-q[0])
            if simd_dot(a,b)<=0 { inversions += 1 }
            shortest = min(shortest,simd_length(b)/simd_length(a))
          }
        }
      }
      if actor.skin=="kavya-photo" { XCTAssertGreaterThan(braid,100,name) }
      XCTAssertGreaterThan(lifted.count,100,name)
      XCTAssertGreaterThan(moved,2000,name)
      XCTAssertLessThan(adjustment,0.018,name)
      XCTAssertEqual(inversions,0,name)
      XCTAssertGreaterThan(shortest,0.24,name)
    }
  }

  @MainActor func testFittedHairlineFollowsTheSkullAcrossTurnsAndShortLocksHoldInAWind() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let source = actor.parts.map(\.binding)
      let bindings = CompactGarment.fitted(source,compact:actor.skin=="kavya-photo") ?? source
      let groom = try XCTUnwrap(CompactGroom(bindings))
      for yaw: Float in [-0.48,0,0.48] {
        let pose = try XCTUnwrap(actor.motion.palette(input:.init(gesture:0.65,headAngles:[yaw,0.11,0])))
        var bed = Set<V3>()
        for part in bindings {
          let m = part.mesh
          for s in m.submeshes where s.material.rawValue == 2 {
            for i in stride(from:s.indexRange.lowerBound,to:s.indexRange.upperBound,by:3) {
              let v = (0..<3).map { m.vertices[Int(m.indices[i+$0])] }
              if v.allSatisfy({$0.uv == .zero}) {bed.formUnion(v.map(\.position))}
            }
          }
        }
        var scalp = [(V3,V3)]()
        for binding in bindings {
          let m = binding.mesh
          var done = Set<UInt16>()
          for s in m.submeshes where s.material.rawValue == 1 {
            for index in m.indices[s.indexRange] where done.insert(index).inserted {
              let n = Int(index), skin = binding.influences[n], q = m.vertices[n].position
              guard q.y > 1.49 else { continue }
              let h = (0..<4).reduce(Float.zero) { $0 + (skin.jointIndices[$1] == 5 ? skin.weights[$1] : 0) }
              guard h > 0.45 else { continue }
              var p = V4.zero
              for j in 0..<4 { p += (pose[Int(skin.jointIndices[j])]*V4(q,1))*skin.weights[j] }
              scalp.append((q,V3(p.x,p.y,p.z)))
            }
          }
        }
        func skin(_ p: V3, _ weight: Float) -> V3 {
          let v = V4(p,1)
          let a = pose[4]*v, b = pose[5]*v
          let point = a+(b-a)*weight
          return V3(point.x,point.y,point.z)
        }
        var opening: Float = 0
        var checked = 0
        for sample in groom.samples.values where sample.root < 0.2 && bed.contains(sample.vertex.position) {
          let p = sample.vertex.position
          guard let (q,posed) = scalp.min(by: { simd_distance_squared($0.0,p)<simd_distance_squared($1.0,p) })
            else { continue }
          let rest = simd_distance(p,q)
          let gap = simd_distance(skin(p,sample.head),posed)
          opening = max(opening,gap-rest)
          checked += 1
        }
        var flipped = 0, triangles = 0, largest: Float = 0
        for binding in bindings {
          let mesh = binding.mesh
          for part in mesh.submeshes where part.material.rawValue == 2 {
            for i in stride(from:part.indexRange.lowerBound,to:part.indexRange.upperBound,by:3) {
              let source = (0..<3).map { mesh.vertices[Int(mesh.indices[i+$0])] }
              let locks = source.compactMap { groom.samples[$0.position] }
              guard locks.count == 3 else { continue }
              let h = (locks[0].head+locks[1].head+locks[2].head)/3
              let rest = locks.map { skin($0.vertex.position,h) }
              let baseline = simd_cross(rest[1]-rest[0],rest[2]-rest[0])
              for (t,wind) in [(Float(0),V3(1,0,0)),(Float(1),V3(-1,0,0)),(Float(2),V3(0,0,1)),(Float(4),V3(0,0,-1))] {
                let swept = locks.map { sample -> V3 in
                  let p = sample.vertex.position
                  let phase = t*1.88495559+p.y*19+p.x*15
                  let drift = sample.vertex.uv.y*0.065*(0.052+0.018*sin(phase))
                  largest = max(largest,abs(drift))
                  return skin(p,sample.head)+wind*drift
                }
                let b = simd_cross(swept[1]-swept[0],swept[2]-swept[0])
                if simd_dot(baseline,b)<=0 { flipped += 1 }
                triangles += 1
              }
            }
          }
        }
        XCTAssertGreaterThan(checked,75)
        XCTAssertLessThan(opening,0.0001)
        XCTAssertGreaterThan(triangles,7900)
        XCTAssertEqual(flipped,0,"\(name) at \(yaw)")
        XCTAssertGreaterThan(largest,0.0007)
        XCTAssertLessThan(largest,0.00085)
      }
    }
  }
}
