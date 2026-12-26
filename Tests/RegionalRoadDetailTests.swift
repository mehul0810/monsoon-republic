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
