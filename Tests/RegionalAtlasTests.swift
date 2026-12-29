import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalAtlasTests: XCTestCase {
  func testBoundsSectorBudgetAndOrderedDestinations() {
    XCTAssertEqual(RegionalAtlas.bounds.upper-RegionalAtlas.bounds.lower,[6000,4000])
    var visited = Set<RegionalAtlas.Sector>()
    for z in 0..<20 { for x in 0..<30 {
      let s=RegionalAtlas.Sector(x,z), active=RegionalAtlas.nearby(s.lower+[100,100])
      XCTAssertTrue(active.contains(s))
      XCTAssertLessThanOrEqual(active.count,25)
      visited.formUnion(active)
    }}
    XCTAssertEqual(visited.count,600)
    XCTAssertEqual(RegionalAtlas.stops.count,5)
    for stop in RegionalAtlas.stops { XCTAssertLessThan(RegionalAtlas.carriageway(stop.point).distance,0.1,stop.name) }
  }
  func testStandardWorldBuildsEverySectorWithinTheStreamingBudget() throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard region only") }
    var cells = 0, wet = 0, peak = 0, leaves = 0
    var water = [SIMD2<Float>: Float]()
    for z in 0..<20 {
      for x in 0..<30 {
        let sector = RegionalAtlas.Sector(x,z)
        let kit = QuarterStreetscape(region:sector)
        let count = kit.batches.values.reduce(0) { $0 + $1.count }
        let bytes = count * MemoryLayout<QuarterVertex>.stride
        XCTAssertLessThanOrEqual(bytes,RegionalGroundWindow<Int>.sectorBytes,"Sector \(x),\(z)")
        peak = max(peak,bytes)
        cells += 1
        if let vertices = kit.batches[.harbourWater], !vertices.isEmpty {
          wet += 1
          for v in vertices {
            let point = SIMD2(v.p.x,v.p.z)
            let rel = point-sector.lower
            guard rel.x == 0 || rel.y == 0 || rel.x == 200 || rel.y == 200 else { continue }
            if let depth = water[point] { XCTAssertEqual(depth,v.uv.y,accuracy:0.0001) }
            else { water[point] = v.uv.y }
          }
        }
        if let foliage = kit.batches[.districtLeaf], !foliage.isEmpty { leaves += 1 }
      }
    }
    XCTAssertEqual(cells,600)
    XCTAssertGreaterThan(wet,60)
    XCTAssertGreaterThan(leaves,20)
    print("Regional sector survey",cells,"water",wet,"foliage",leaves,"peak geometry bytes",peak)
  }

  func testWalkAcrossBothBridgesAndStopAtOpenWater() throws {
    let layout=try DistrictLayout.loadRegion()
    func walk(_ start: SIMD2<Float>, _ dest: SIMD2<Float>, _ count: Int) -> SIMD2<Float> {
      var s=QuarterSession(layout)
      let v=dest-start
      s.scene.player.position=start;s.yaw=atan2(v.x,-v.y);s.facing=s.yaw
      s.input.key(13,pressed:true)
      for _ in 0..<count {
        let remaining=dest-s.scene.player.position
        if simd_length(remaining)<=0.11 { break }
        let desired=atan2(remaining.x,-remaining.y)
        s.look(dx:atan2(sin(desired-s.yaw),cos(desired-s.yaw))/0.0028,dy:0)
        s.advance(StreetSimulation.fixedStep)
      }
      return s.scene.player.position
    }
    for i in [10,15] {
      let a=RegionalAtlas.road[i-1],b=RegionalAtlas.road[i]
      let start=SIMD2(a.x,a.z),finish=SIMD2(b.x,b.z)
      XCTAssertLessThan(simd_distance(walk(start,finish,40000),finish),0.17,"bridge leg \(i)")
    }
    let seaside=SIMD2<Float>(1150,RegionalAtlas.shoreline(1150)-6)
    let stopped=walk(seaside,seaside+[0,20],500)
    XCTAssertGreaterThan(stopped.y,seaside.y+2)
    XCTAssertGreaterThanOrEqual(RegionalAtlas.bank(stopped),1.27)
    XCTAssertLessThan(stopped.y,RegionalAtlas.shoreline(stopped.x))
  }

  func testRouteGradesTwoBridgesAndBanks() {
    var onWater=false, crossings=0
    for i in 1..<RegionalAtlas.road.count {
      let a=RegionalAtlas.road[i-1], b=RegionalAtlas.road[i]
      let delta=SIMD2(b.x-a.x,b.z-a.z), n=Int(ceil(simd_length(delta)/3))
      XCTAssertLessThan(abs(b.y-a.y)/simd_length(delta),0.09)
      for k in 0..<n {
        let p=SIMD2(a.x,a.z)+Float(k)/Float(n)*delta
        XCTAssertTrue(RegionalAtlas.passable(p,radius:1.2))
        if k.isMultiple(of:2) {
          for site in RegionalAtlas.sites {
            XCTAssertFalse(site.bounds.contains(p,margin:3), "Site \(site.center) intrudes on leg \(i)")
          }
        }
        let wet=RegionalAtlas.bank(p)<0
        if wet && !onWater { crossings+=1 }
        onWater=wet
        if wet { XCTAssertGreaterThan(RegionalAtlas.surface(p),RegionalAtlas.waterLevel(p)+1) }
      }
    }
    XCTAssertEqual(crossings,2)
    XCTAssertFalse(RegionalAtlas.passable([-1450,-990],radius:0.3))
    XCTAssertFalse(RegionalAtlas.passable([1100,800],radius:0.3))
    XCTAssertGreaterThan(RegionalAtlas.ground([2300,-2860]),500)
  }
}
