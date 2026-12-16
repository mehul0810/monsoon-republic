import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalCanopyTests: XCTestCase {
  func testRootFollowsTheVisibleFanAtBothEdgeResolutions() throws {
    try XCTSkipUnless(RegionalAtlas.landscape,"Requires MR_LANDSCAPE=1")
    // Midway from the patch centre to a 10 m split on a sector edge,
    // and then to the long unsplit edge on the opposite side.
    let centre = SIMD2<Float>(-580,-1580)
    let h = RegionalAtlas.ground(centre)
    let split = RegionalAtlas.ground([-600,-1590])
    let cornerA = RegionalAtlas.ground([-560,-1600])
    let cornerB = RegionalAtlas.ground([-560,-1560])
    XCTAssertEqual(RegionalCanopy.backdropHeight(centre),h)
    XCTAssertEqual(RegionalCanopy.backdropHeight([-590,-1585]),(h+split)/2,accuracy:0.0001)
    let opposite = (cornerA*0.75 + cornerB*0.25 + h)/2
    XCTAssertEqual(RegionalCanopy.backdropHeight([-570,-1585]),opposite,accuracy:0.0001)
    XCTAssertEqual(RegionalCanopy.backdropHeight([-600,-1590]),split,accuracy:0.0001)
  }

  func testSeededFormsRetainRootAndFitOriginalPerTreeBudgets() throws {
    try XCTSkipUnless(RegionalAtlas.landscape,"Requires MR_LANDSCAPE=1")
    var forms = Set<RegionalCanopy.Form>()
    var checked = 0
    let patches: [SIMD2<Float>] = [[-410,-1530],[-2400,-1480],[-2380,90],[890,372],[890,-1850]]
    for patch in patches {
      var count = 0
      var heights = Set<Float>()
      for j in -5...5 {
        for i in -5...5 where count < 8 || (patch.y == 90 && !forms.contains(.mangrove)) {
          let x = Int(floor(patch.x/32))+i, z = Int(floor(patch.y/32))+j
          guard let source = RegionalAtlas.tree(cellX:x,cellZ:z) else { continue }
          let tree = RegionalCanopy(source)
          guard count < 8 || tree.form == .mangrove else { continue }
          forms.insert(tree.form)
          count += 1
          checked += 1
          heights.insert(tree.height)
          var near = QuarterStreetscape(), replay = QuarterStreetscape()
          tree.appendNear(to:&near)
          RegionalCanopy(source).appendNear(to:&replay)
          let leaves = try XCTUnwrap(near.batches[.districtLeaf])
          let bark = try XCTUnwrap(near.batches[.wood])
          XCTAssertEqual(leaves.count, tree.form == .cedar ? 192 : 720)
          XCTAssertEqual(leaves.count + bark.count,
                         tree.form == .cedar ? 240 : (source.mangrove ? 1128 : 984))
          let repeatLeaves = try XCTUnwrap(replay.batches[.districtLeaf])
          XCTAssertEqual(leaves.count,repeatLeaves.count)
          XCTAssertTrue(zip(leaves,repeatLeaves).allSatisfy {
            $0.p == $1.p && $0.tint == $1.tint && $0.uv == $1.uv && $0.n == $1.n
          })
          let ground = RegionalAtlas.meshGround(source.center)
          XCTAssertLessThan(try XCTUnwrap(bark.first).p.y,ground)
          if tree.form == .cedar {
            XCTAssertTrue(leaves.allSatisfy { $0.p.y > ground + 1.9 })
          } else {
            XCTAssertTrue(leaves.allSatisfy { $0.p.y > ground })
            // Each mass must have a shaded underside and distinct crest.
            var crests = Set<Float>()
            for start in stride(from:0,to:leaves.count,by:60) {
              let cap = leaves[start], base = leaves[start+10]
              crests.insert(cap.p.y)
              XCTAssertLessThan(base.n.y,-0.99)
              XCTAssertGreaterThan(cap.n.y,0.99)
              XCTAssertLessThan(base.tint.y,cap.tint.y * 0.5)
              XCTAssertLessThan(base.p.y,cap.p.y)
            }
            XCTAssertGreaterThanOrEqual(crests.count,8)
          }
          XCTAssertTrue(leaves.allSatisfy {
            (0...1).contains($0.uv.x) && (0...1).contains($0.uv.y) &&
            abs(simd_length($0.n)-1) < 0.001
          })
          var far = [QuarterVertex]()
          tree.appendDistant(to:&far)
          XCTAssertEqual(far.count,15)
          for start in stride(from:0,to:far.count,by:3) {
            let a = far[start+1].p-far[start].p, b = far[start+2].p-far[start].p
            XCTAssertGreaterThan(a.z*b.x-a.x*b.z,0.001)
          }
          XCTAssertTrue(far.allSatisfy { SIMD2($0.uv.x-4000,$0.uv.y) == source.center })
          XCTAssertEqual(far.filter { $0.tint.w == 1 }.count,6)
          XCTAssertEqual(far.filter { $0.tint.w == 0 }.count,6)
          let distantGround = RegionalCanopy.backdropHeight(source.center)
          XCTAssertLessThan(try XCTUnwrap(far.first).p.y,distantGround)
          let nearHeight = try XCTUnwrap(leaves.map { $0.p.y }.max()) - ground
          let farHeight = try XCTUnwrap(far.map { $0.p.y }.max()) - distantGround
          XCTAssertEqual(nearHeight,farHeight,accuracy:tree.height*0.12)
        }
      }
      XCTAssertGreaterThanOrEqual(heights.count,4)
    }
    XCTAssertEqual(forms,Set(RegionalCanopy.Form.allCases))
    print("Regional tree profiles checked",checked,"forms",forms.count)
  }
}
