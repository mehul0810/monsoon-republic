import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalRiverStonesTests: XCTestCase {
  private struct Edge: Hashable {
    let a, b: V4
    var reverse: Edge { Edge(a:b,b:a) }
  }

  func testClosedShoalsAreGroundedAndClearOfWalkableLand() throws {
    var kit = QuarterStreetscape()
    kit.riverStones()
    guard RegionalAtlas.landscape else {
      XCTAssertTrue(kit.batches.isEmpty)
      return
    }
    let rocks = try XCTUnwrap(kit.batches[.cement])
    XCTAssertEqual(kit.batches.count,1)
    XCTAssertGreaterThan(rocks.count,5000)
    XCTAssertLessThanOrEqual(rocks.count,8700)
    XCTAssertTrue(rocks.count.isMultiple(of:3))
    var edges = Set<Edge>()
    var crest = Set<V4>(), bank = Set<V4>(), embedded = Set<V4>()
    var peaks = Set<V4>()
    for (i,v) in rocks.enumerated() {
      let next = rocks[i%3 == 2 ? i-2 : i+1].p
      let edge = Edge(a:v.p,b:next)
      XCTAssertNotEqual(v.p,next)
      XCTAssertTrue(edges.insert(edge).inserted)
      XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
      let q = SIMD2(v.p.x,v.p.z)
      let clearance = RegionalAtlas.bank(q)
      XCTAssertLessThan(clearance,0)
      XCTAssertFalse(RegionalAtlas.passable(q,radius:0))
      let height = v.p.y-RegionalAtlas.waterLevel(q)
      if height > 0.2 {
        crest.insert(v.p)
        if clearance > -17 { bank.insert(v.p) }
        if clearance < -38 { peaks.insert(v.p) }
      }
      if v.p.y < RegionalAtlas.meshGround(q) { embedded.insert(v.p) }
    }
    XCTAssertTrue(edges.allSatisfy { edges.contains($0.reverse) })
    XCTAssertGreaterThan(embedded.count,100)
    XCTAssertGreaterThan(bank.count,30)
    XCTAssertGreaterThan(peaks.count,30)
    XCTAssertTrue(crest.contains { $0.z < -2280 })
    XCTAssertTrue(crest.contains { $0.z > -2240 })
    XCTAssertTrue(crest.contains { $0.x < -350 && $0.z < -2240 })
    XCTAssertTrue(crest.contains { $0.x > -208 && $0.z > -2280 })

    var repeated = QuarterStreetscape()
    repeated.riverStones()
    let replay = try XCTUnwrap(repeated.batches[.cement])
    XCTAssertEqual(replay.count,rocks.count)
    XCTAssertTrue(zip(rocks,replay).allSatisfy {
      $0.p == $1.p && $0.n == $1.n && $0.uv == $1.uv && $0.tint == $1.tint
    })
    print("River stone vertices",rocks.count,"exposed across drop",crest.count)
  }
}
