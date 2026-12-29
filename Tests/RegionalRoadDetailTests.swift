import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalRoadDetailTests: XCTestCase {
  func testVergeScatterIsDeterministicAndOutsideTheShoulder() {
    var distinct = Set<Float>()
    for i in 0..<64 {
      let samples = QuarterStreetscape.roadVergeSamples(segment:4,strip:i)
      XCTAssertEqual(samples,QuarterStreetscape.roadVergeSamples(segment:4,strip:i))
      XCTAssertEqual(samples.count,4)
      XCTAssertEqual(samples.filter { $0.offset>0 }.count,2)
      for s in samples {
        XCTAssertTrue((0.13...0.87).contains(s.progress))
        XCTAssertTrue((8.29...10.51).contains(abs(s.offset)))
        XCTAssertTrue((0.3...0.66).contains(s.width))
        XCTAssertTrue((0.2...0.52).contains(s.height))
        XCTAssertTrue((0..<3).allSatisfy { s.tint[$0].isFinite && s.tint[$0]>0 })
        distinct.insert(s.offset)
      }
    }
    XCTAssertGreaterThan(distinct.count,20)
  }

  func testReedsStayInTheClearedPatchAndUseOnlyTheScrubBudget() {
    let p = SIMD2<Float>(-1616.4264,-543.4257)
    for sample in QuarterStreetscape.roadVergeSamples(segment:10,strip:18)
      + QuarterStreetscape.coastalScrub(segment:3,strip:1) {
      var kit = QuarterStreetscape()
      kit.vergeReeds(sample,at:p)
      let patch = kit.batches[.districtLeaf,default:[]]
      XCTAssertEqual(patch.count,96)
      for (i,v) in patch.enumerated() {
        XCTAssertLessThan(simd_distance(SIMD2(v.p.x,v.p.z),p),sample.width)
        XCTAssertEqual(simd_length(V3(v.n.x,v.n.y,v.n.z)),1,accuracy:0.00001)
        XCTAssertEqual(v.uv.y,i%3 == 2 ? 1 : 0)
        let ground = RegionalAtlas.meshGround([v.p.x,v.p.z])
        if i%3 == 2 { XCTAssertGreaterThan(v.p.y,ground) }
        else { XCTAssertEqual(v.p.y,ground-0.095,accuracy:0.0001) }
      }
    }
  }

  func testWheelWearFollowsBothRoadEndsRightUpToTheGravel() throws {
    let road = RegionalAtlas.road
    for i in [0,road.count-1] {
      let p = road[i], start = SIMD2(p.x,p.z)
      let d = i == 0 ? road[1]-p : p-road[i-1]
      let side = simd_normalize(SIMD2(-d.z,d.x))
      let cell = (start-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
      let kit = QuarterStreetscape(region:.init(Int(cell.x),Int(cell.y)))
      let vertices = try XCTUnwrap(kit.batches[.asphalt])
      var interior = 0
      for v in vertices {
        let offset = SIMD2(v.p.x,v.p.z)-start
        guard simd_length(offset) < 24 else { continue }
        let across = simd_dot(offset,side)
        XCTAssertEqual(v.tint.w-8,across,accuracy:0.001)
        XCTAssertEqual(v.uv.x,v.p.x*0.5)
        XCTAssertEqual(v.uv.y,v.p.z*0.5)
        if abs(across) < 5.4 { interior += 1 }
      }
      XCTAssertGreaterThan(interior,20)
    }
  }

  func testPaintFollowsGradeAndStaysInsideDeck() {
    for bridge in [false,true] {
      var kit = QuarterStreetscape()
      kit.laneEdgeDetail(lo:0,hi:1,bridge:bridge) { t,x,lift in
        [x,0.5*t+lift,-6*t]
      }
      let paint = kit.batches[.marking,default:[]]
      XCTAssertEqual(paint.count,bridge ? 72 : 24)
      for v in paint {
        XCTAssertTrue((4.5...5.38).contains(abs(v.p.x)))
        XCTAssertTrue((-6...0).contains(v.p.z))
        XCTAssertEqual(v.p.y,-v.p.z/12+0.069,accuracy:0.0001)
        XCTAssertGreaterThan(v.n.y,0.99)
      }
    }
  }

  func testLightingOwnedOncePerSiteAndClearOfPedestrians() {
    var lenses = 0
    for x in 0..<30 {
      for z in 0..<20 {
        var kit = QuarterStreetscape()
        kit.regionalRoadDetail(RegionalAtlas.Sector(x,z))
        XCTAssertLessThanOrEqual(kit.batches.values.reduce(0) { $0+$1.count },3_240)
        lenses += kit.batches[.streetLamp,default:[]].count
        for group in kit.batches.values {
          for v in group {
            XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
            XCTAssertTrue(v.p.y.isFinite)
            let site = RegionalAtlas.sites.first { item in
              (item.kind == .station || item.kind == .warehouse)
                && item.bounds.contains([v.p.x,v.p.z],margin:5)
            }
            guard let site else { return XCTFail("Unanchored trim") }
            XCTAssertGreaterThan(v.p.y,RegionalAtlas.ground(site.center)+2.8)
          }
        }
      }
    }
    XCTAssertEqual(lenses,3*16*6+8*4*36)
  }
}
