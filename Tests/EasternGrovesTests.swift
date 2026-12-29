import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class EasternGrovesTests: XCTestCase {
  func testUnderstoryFollowsTerrainAndStaysInsideTheClearRootArea() throws {
    guard !RegionalAtlas.rebuilt else { return }
    var trees = 0
    for z in -5...12 { for x in 10...63 {
      guard let tree = RegionalAtlas.tree(cellX:x,cellZ:z), tree.eastern else { continue }
      var kit = QuarterStreetscape()
      kit.groveUnderstory(tree)
      let leaves = try XCTUnwrap(kit.batches[.districtLeaf])
      XCTAssertTrue((3...5).contains(leaves.count/96))
      for v in leaves {
        let p = SIMD2(v.p.x,v.p.z)
        XCTAssertLessThan(simd_distance(p,tree.center),6)
        if v.uv.y == 0 {
          XCTAssertEqual(v.p.y,RegionalAtlas.meshGround(p)-0.095,accuracy:0.001)
        }
      }
      if trees % 23 == 0 {
        var replay = QuarterStreetscape()
        replay.groveUnderstory(tree)
        XCTAssertEqual(replay.batches[.districtLeaf]?.map(\.p),leaves.map(\.p))
      }
      trees += 1
    }}
    XCTAssertGreaterThan(trees,110)
  }

  func testCoastalBoughsAreRootedRepeatableAndClearOfTheRoad() throws {
    guard !RegionalAtlas.rebuilt else { return }
    var checked = 0
    var minimum = Float.infinity, lowest = minimum
    for z in -5...12 {
      for x in 10...63 {
        guard let tree = RegionalAtlas.tree(cellX:x,cellZ:z), tree.eastern, !tree.palm else { continue }
        var kit = QuarterStreetscape()
        RegionalCanopy(tree).appendNear(to:&kit)
        let trunk = try XCTUnwrap(kit.batches[.wood])
        guard trunk.count == 264 else { return XCTFail("Unexpected trunk vertex count") }
        XCTAssertEqual(trunk[0].p,trunk[47].p)
        XCTAssertEqual(trunk[0].n,trunk[47].n)
        XCTAssertEqual(trunk[0].uv.x,0)
        XCTAssertEqual(trunk[47].uv.x,1)
        XCTAssertTrue(trunk.allSatisfy { $0.tint.w == 2 && abs(simd_length($0.n)-1)<0.0001 })
        let sprays = try XCTUnwrap(kit.batches[.coastalBough])
        XCTAssertEqual(sprays.count,12*12*6)
        let ground = RegionalAtlas.meshGround(tree.center)
        var radial: Float = 0
        for v in sprays {
          let p = SIMD2(v.p.x,v.p.z)
          radial = max(radial,simd_distance(p,tree.center))
          lowest = min(lowest,v.p.y-ground)
        }
        // The distance field is one-Lipschitz. A radial bound includes not
        // only the corners checked above, but also the full triangle faces.
        minimum = min(minimum,RegionalAtlas.carriageway(tree.center).distance-radial)
        if checked%17 == 0 {
          var replay = QuarterStreetscape()
          RegionalCanopy(tree).appendNear(to:&replay)
          let copy = try XCTUnwrap(replay.batches[.coastalBough])
          XCTAssertEqual(sprays.map(\.p),copy.map(\.p))
          XCTAssertEqual(sprays.map(\.tint),copy.map(\.tint))
          for v in copy {
            XCTAssertTrue([Float(0),1].contains(v.uv.x) && [Float(0),1].contains(v.uv.y))
            XCTAssertEqual(simd_length(v.n),1,accuracy:0.00001)
          }
        }
        checked += 1
      }
    }
    XCTAssertGreaterThan(checked,65)
    XCTAssertGreaterThan(minimum,8.1)
    XCTAssertGreaterThan(lowest,0.5)
    print("Measured coastal crowns",checked,"min radius to road",minimum,"lowest above root",lowest)
  }

  func testRoadAndFootwayClearanceAndRootOwnership() throws {
    guard !RegionalAtlas.rebuilt else { return }
    var palms = 0, figs = 0, near = 0
    var roots = Set<SIMD2<Float>>()
    for z in -5...12 {
      for x in 10...63 {
        guard let tree = RegionalAtlas.tree(cellX:x,cellZ:z) else { continue }
        let p = tree.center, distance = RegionalAtlas.carriageway(p).distance
        XCTAssertTrue(tree.eastern)
        XCTAssertTrue(roots.insert(p).inserted)
        XCTAssertTrue((14.5...146).contains(distance))
        XCTAssertTrue(RegionalFootways.clear(p,radius:7))
        XCTAssertGreaterThan(RegionalAtlas.bank(p),28)
        XCTAssertFalse(RegionalAtlas.sites.contains { $0.bounds.contains(p,margin:12) })
        XCTAssertEqual(Int(floor(p.x/32)),x)
        XCTAssertEqual(Int(floor(p.y/32)),z)
        XCTAssertFalse(RegionalAtlas.passable(p,radius:0.28))
        XCTAssertTrue(EasternGroves.blocksCar(Pose(position:p,heading:.pi/6)))
        if tree.palm { palms += 1 } else {
          XCTAssertEqual(RegionalCanopy(tree).form,.fig)
          figs += 1
        }
        if distance < 43 { near += 1 }
      }
    }
    XCTAssertGreaterThan(palms,45)
    XCTAssertGreaterThan(figs,65)
    XCTAssertGreaterThan(near,35)
    XCTAssertLessThan(roots.count,480)
    for i in 1...5 {
      let a = RegionalAtlas.road[i-1], b = RegionalAtlas.road[i]
      let p = SIMD2(a.x,a.z), v = SIMD2(b.x,b.z)-p
      let f = simd_normalize(v), side = SIMD2(-f.y,f.x)
      for j in 0...160 {
        for k: Float in [-4,0,4] {
          let road = p + v*(Float(j)/160)+side*k
          let car = Pose(position:road,heading:atan2(f.x,-f.y))
          XCTAssertTrue(RegionalAtlas.passable(road,radius:0.28))
          XCTAssertFalse(EasternGroves.blocksCar(car))
        }
      }
    }
  }

  func testTrunksBlockTheMiddleOfTheCarAndClipChaseAcrossCellEdges() throws {
    guard !RegionalAtlas.rebuilt else { return }
    var exercised = 0
    for z in -5...12 {
      for x in 32...63 {
        guard let tree = RegionalAtlas.tree(cellX:x,cellZ:z),
              tree.center.x-Float(x*32)<=6 else { continue }
        let p = tree.center, y = RegionalAtlas.meshGround(p)+1.4
        XCTAssertTrue(EasternGroves.blocksCar(Pose(position:p+[0,1.8],heading:0)))
        XCTAssertFalse(EasternGroves.blocksCar(Pose(position:p+[1.5,0],heading:0)))
        let aim = p-[6.8,0]
        let target = V3(aim.x,y,aim.y), eye = target+[9,0,0]
        let clipped = EasternGroves.clearEye(anchor:aim,target:target,eye:eye,blockers:[])
        XCTAssertGreaterThan(clipped.x,target.x+5)
        XCTAssertLessThan(clipped.x,p.x-0.4)
        let away = target-[4,0,0]
        XCTAssertEqual(EasternGroves.clearEye(anchor:aim,target:target,eye:away,blockers:[]),away)
        exercised += 1
      }
    }
    XCTAssertGreaterThan(exercised,3)
  }

  func testCoverageMeetsExactlyAcrossSectorSeamsAndStaysWithinUploadLimit() {
    guard !RegionalAtlas.rebuilt else { return }
    var colours = Set<V3>()
    var maxBytes = 0
    for z in 14...17 {
      for x in 16...25 {
        let s = RegionalAtlas.Sector(x,z)
        let kit = QuarterStreetscape(region:s)
        let bytes = kit.batches.values.reduce(0) { $0+$1.count } * MemoryLayout<QuarterVertex>.stride
        maxBytes = max(maxBytes,bytes)
        XCTAssertLessThanOrEqual(bytes,RegionalGroundWindow<Int>.sectorBytes)
        let a = RegionalTerrainGrid(origin:s.lower, columns:20,rows:20,step:10)
        let b = RegionalTerrainGrid(origin:s.lower+[200,0], columns:20,rows:20,step:10)
        let c = RegionalTerrainGrid(origin:s.lower+[0,200], columns:20,rows:20,step:10)
        for j in 0...20 {
          let top = a[j,20], bottom = c[j,0]
          XCTAssertEqual(top.p,bottom.p)
          XCTAssertEqual(top.n,bottom.n)
          XCTAssertEqual(top.uv,bottom.uv)
          XCTAssertEqual(top.tint,bottom.tint)
          let left = a[20,j], right = b[0,j]
          XCTAssertEqual(left.p,right.p)
          XCTAssertEqual(left.n,right.n)
          XCTAssertEqual(left.uv,right.uv)
          XCTAssertEqual(left.tint,right.tint)
          colours.insert(V3(left.tint.x,left.tint.y,left.tint.z))
        }
      }
    }
    XCTAssertGreaterThan(colours.count,200)
    print("Varsha–Sagar eastern verge largest of 40 sectors",maxBytes,"bytes")
  }

  func testUnderstoryVariesByStripAndStaysBeyondShoulder() {
    var counts = Set<Int>()
    for i in 0..<64 {
      let sample = QuarterStreetscape.coastalScrub(segment:4,strip:i)
      XCTAssertEqual(sample,QuarterStreetscape.coastalScrub(segment:4,strip:i))
      XCTAssertLessThanOrEqual(sample.count,8)
      counts.insert(sample.count)
      for blade in sample {
        XCTAssertGreaterThan(abs(blade.offset)-blade.width,9.3)
        XCTAssertTrue((0...1).contains(blade.progress))
        XCTAssertLessThan(blade.height,1.51)
      }
    }
    XCTAssertGreaterThan(counts.count,2)
    XCTAssertTrue(QuarterStreetscape.coastalScrub(segment:6,strip:4).isEmpty)
  }
}
