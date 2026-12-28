import AegisCore
import MonsoonAssets
import AegisAssets
import XCTest
import simd
@testable import MonsoonApplication

final class CompactGarmentTests: XCTestCase {
  private typealias Point = SIMD3<Float>

  // Compare geometric edges across UV and file splits. Exact weights on the
  // shared vertices guarantee the same transform for every animation palette.
  private func verify(_ original: [SkinBinding], _ fitted: [SkinBinding]) throws {
    XCTAssertEqual(fitted.count,original.count)
    var shared = [Point:SkinBinding.Influences]()
    var collar = Set<Point>()
    var flank = Set<Point>()
    var edges = [Set<Point>:Int]()
    var change = [UInt16:Int]()
    for (before,after) in zip(original,fitted) {
      XCTAssertEqual(before.skeleton.joints,after.skeleton.joints)
      XCTAssertEqual(before.mesh.materials,after.mesh.materials)
      XCTAssertEqual(before.mesh.vertices.count,after.mesh.vertices.count)
      XCTAssertEqual(before.mesh.submeshes.count,after.mesh.submeshes.count)
      for (a,b) in zip(before.mesh.submeshes,after.mesh.submeshes) {
        let slot = a.material.rawValue
        XCTAssertEqual(a.material,b.material)
        change[slot,default:0] += b.indexRange.count - a.indexRange.count
        if slot != 0 && slot != 3 {
          XCTAssertEqual(before.mesh.indices[a.indexRange],after.mesh.indices[b.indexRange])
          for index in Set(before.mesh.indices[a.indexRange]) {
            let i = Int(index)
            XCTAssertEqual(before.mesh.vertices[i],after.mesh.vertices[i])
            XCTAssertEqual(before.influences[i],after.influences[i])
          }
          continue
        }
        let mesh = after.mesh
        for start in stride(from:b.indexRange.lowerBound,to:b.indexRange.upperBound,by:3) {
          let ids = mesh.indices[start..<(start+3)].map(Int.init)
          let points = ids.map { mesh.vertices[$0].position }
          for j in 0..<3 {
            let p = points[j], i = ids[j]
            let v = mesh.vertices[i], old = before.mesh.vertices[i]
            XCTAssertEqual(v.uv,old.uv)
            XCTAssertEqual(v.normal,old.normal)
            if p != old.position {
              XCTAssertEqual(simd_distance(p,old.position),0.0015,accuracy:0.000002)
              if slot == 0 { shared[p] = after.influences[i] }
              else { collar.insert(p) }
            }
            if slot == 0 {
              XCTAssertFalse((0.137...0.159).contains(abs(p.x)) && (0.934...0.993).contains(p.y)
                && (0.029...0.083).contains(p.z))
            } else if before.influences[i] != after.influences[i] {
              flank.insert(p)
              XCTAssertEqual(after.influences[i].jointIndices,[1,2,0,0])
              XCTAssertEqual(after.influences[i].weights.x + after.influences[i].weights.y,1,accuracy:0.00001)
            }
            edges[[p,points[(j+1)%3]],default:0] += 1
          }
        }
      }
    }
    XCTAssertEqual(change[0],-36)
    XCTAssertEqual(change[3],-162)
    XCTAssertEqual(collar.count,72)
    XCTAssertEqual(collar,Set(shared.keys))
    XCTAssertEqual(flank.count,16)
    for part in fitted {
      for sub in part.mesh.submeshes where sub.material.rawValue == 3 {
        for index in Set(part.mesh.indices[sub.indexRange]) {
          let i = Int(index)
          if let skin = shared[part.mesh.vertices[i].position] {
            XCTAssertEqual(skin,part.influences[i])
          }
        }
      }
    }
    for (edge,count) in edges where !edge.isDisjoint(with:collar) || !edge.isDisjoint(with:flank) {
      XCTAssertEqual(count,2,"Open or duplicated seam at \(edge)")
    }
    for (edge,count) in edges where count == 1 {
      XCTAssertFalse(edge.allSatisfy { (0.119...0.126).contains(abs($0.x)) &&
        (1.346...1.349).contains($0.y) && (0.072...0.078).contains($0.z) })
    }
  }

  func testRolledNecklineSharesTheSkinPaletteAtEveryRimVertex() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let url = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:url,useHighFidelityHero:false)
    XCTAssertEqual(cast.actors.count,12)
    for (name,actor) in cast.actors {
      let original = actor.parts.map(\.binding)
      let high = actor.skin == "idris-photo"
      XCTAssertNil(CompactGarment.dressed(original,highSockets:!high))
      let result = try XCTUnwrap(CompactGarment.dressed(original,highSockets:high),name)
      let source = try high ? original : XCTUnwrap(CompactGarment.fitted(original,compact:true))
      let count = high ? 68 : 72
      XCTAssertEqual(result.trim.count,count*3 - (high ? 0 : 2))
      let rim = Set(result.trim.filter { $0.value == 0 }.keys)
      XCTAssertEqual(rim.count,count)
      XCTAssertTrue(result.trim.values.allSatisfy { $0.isFinite && $0 >= 0 })
      var skin = Set<Point>(), cloth = Set<Point>(), band = Set<Point>()
      var weights = [Point:SkinBinding.Influences]()
      var edges = [Set<Point>:Int]()
      var edgeUses = [Set<Point>:Set<UInt16>]()
      for (a,b) in zip(source,result.bindings) {
        XCTAssertEqual(a.mesh.indices,b.mesh.indices)
        XCTAssertEqual(a.influences,b.influences)
        for s in b.mesh.submeshes where s.material.rawValue == 0 || s.material.rawValue == 3 {
          let shirt = s.material.rawValue == 3
          let mesh = b.mesh
          for offset in stride(from:s.indexRange.lowerBound,to:s.indexRange.upperBound,by:3) {
            let ids = mesh.indices[offset..<(offset+3)].map(Int.init)
            let xyz = ids.map { mesh.vertices[$0].position }
            if !shirt && xyz.contains(where:rim.contains) {
              let old = ids.map { a.mesh.vertices[$0].position }
              let before = simd_cross(old[1]-old[0],old[2]-old[0])
              let now = simd_cross(xyz[1]-xyz[0],xyz[2]-xyz[0])
              XCTAssertGreaterThan(simd_dot(now,before),0.18*simd_length_squared(before),name)
            }
            for j in 0..<3 {
              let i = ids[j], p = xyz[j]
              let old = a.mesh.vertices[i], v = mesh.vertices[i]
              if shirt && result.trim[p] != nil { band.insert(p) }
              if old.position != p {
                XCTAssertEqual(v.uv,old.uv)
                XCTAssertEqual(v.tangent,old.tangent)
                XCTAssertEqual(simd_length(v.normal),1,accuracy:0.001)
                XCTAssertLessThanOrEqual(simd_distance(old.position,p),0.075)
              }
              if rim.contains(p) {
                if shirt { cloth.insert(p) } else { skin.insert(p) }
                if let first = weights[p] { XCTAssertEqual(first,b.influences[i],name) }
                weights[p] = b.influences[i]
              }
              let next = xyz[(j+1)%3]
              if rim.contains(p) && rim.contains(next) {
                edges[[p,next],default:0] += 1
                edgeUses[[p,next],default:[]].insert(s.material.rawValue)
              }
            }
          }
        }
      }
      XCTAssertEqual(skin,rim,name)
      XCTAssertEqual(cloth,rim,name)
      XCTAssertEqual(band,Set(result.trim.keys),name)
      // Some skin triangles bridge two rim corners internally. Only a
      // boundary shared by both materials belongs to the actual seam.
      XCTAssertEqual(edgeUses.values.filter { $0 == [0,3] }.count,count)
      XCTAssertEqual(edges.count,high ? 78 : 84)
      XCTAssertTrue(edges.values.allSatisfy { $0 == 2 })
    }
    let hero = try RegionalSkinnedCast(directory:directory,motionURL:url,useHighFidelityHero:true)
    let heroParts = try XCTUnwrap(hero.actors["kavya"]).parts.map(\.binding)
    XCTAssertNil(CompactGarment.dressed(heroParts,highSockets:false))
  }

  func testOnlyRecognizedCompactSeamsAreRepaired() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let url = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:url)
    let compact: Set<String> = ["kavya","mei","amara","ritu","elena","sofia"]
    XCTAssertTrue(compact.isSubset(of:Set(cast.actors.keys)))
    for (name,actor) in cast.actors {
      let original = actor.parts.map { $0.binding }
      XCTAssertNil(CompactGarment.fitted(original,compact:false))
      let fitted = CompactGarment.fitted(original,compact:true)
      if !compact.contains(name) { XCTAssertNil(fitted,name); continue }
      let result = try XCTUnwrap(fitted,name)
      try verify(original,result)
      XCTAssertNil(CompactGarment.fitted(result,compact:true),"A second fit must leave the actor alone")
      var changed = original
      changed[3] = original[2]
      XCTAssertNil(CompactGarment.fitted(changed,compact:true))
    }
    let hero = try RegionalSkinnedCast(directory:directory,motionURL:url,useHighFidelityHero:true)
    let other = try XCTUnwrap(hero.actors["kavya"])
    XCTAssertNil(CompactGarment.fitted(other.parts.map { $0.binding },compact:true))
  }
}
