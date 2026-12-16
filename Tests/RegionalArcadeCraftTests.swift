import MonsoonWorld
import simd
import XCTest

@testable import MonsoonApplication

final class RegionalArcadeCraftTests: XCTestCase {
  typealias Market = RegionalAtlas.CoastMarket

  private func origin(_ i: Int) -> V3 {
    let x = Market.bays[i], z = Market.front
    return [x,RegionalAtlas.surface([x,z]),z]
  }

  func testPierDrainArmAndPendantAnchorsStayClearOfTheShop() throws {
    var west = 0, east = 0
    var sags = Set<Int>()
    for i in Market.bays.indices {
      var kit = QuarterStreetscape()
      let base = origin(i), roof = 6.8+Float(i%3)*0.55
      kit.regionalArcadeCraft(base,index:i,roof:roof)
      guard RegionalAtlas.landscape else {
        XCTAssertTrue(kit.batches.isEmpty)
        continue
      }
      func local(_ v: QuarterVertex) -> V3 { V3(v.p.x,v.p.y,v.p.z)-base }
      let all = kit.batches.values.flatMap { $0 }
      if base.x < 1200 { west += all.count } else { east += all.count }
      XCTAssertTrue(all.allSatisfy {
        let p = local($0)
        return abs(p.x) <= 4.95 && (-0.24...1.91).contains(p.z)
          && (2.49...roof+0.11).contains(p.y) && abs(simd_length($0.n)-1)<0.001
      })
      for batch in kit.batches.values {
        XCTAssertEqual(batch.count%3,0)
        for j in stride(from:0,to:batch.count,by:3) {
          let a = local(batch[j]), b = local(batch[j+1]), c = local(batch[j+2])
          let lo = simd_min(a,simd_min(b,c)), hi = simd_max(a,simd_max(b,c))
          XCTAssertGreaterThan(simd_length_squared(simd_cross(b-a,c-a)),1e-10)
          if hi.y > 3.24 { XCTAssertTrue(lo.x > 4.78 || hi.x < -4.78,"Upper windows") }
          if lo.y < 2.52 { XCTAssertTrue(lo.x > 4.8 || hi.x < -4.8,"Door and displays") }
        }
      }
      let metal = try XCTUnwrap(kit.batches[.metal]).map(local)
      let side: Float = i.isMultiple(of:2) ? 1 : -1
      XCTAssertTrue(metal.contains { $0.x*side>4.8 && $0.y>roof && $0.z<0 })
      XCTAssertTrue(metal.contains { $0.x*side>4.8 && $0.y<2.79 && $0.z<0 })
      let wire = try XCTUnwrap(kit.batches[.painted]).map(local).filter { $0.z > 0.75 }
      for hand: Float in [-1,1] {
        XCTAssertTrue(wire.contains { abs($0.x-hand*3.82)<0.001 && abs($0.z-0.8)<0.001
          && (2.80...2.99).contains($0.y) })
        XCTAssertTrue(metal.contains { abs($0.x-hand*4.665)<0.05 && $0.z>1.88 && $0.y<2.72 })
      }
      let low = try XCTUnwrap(wire.map { $0.y }.min())
      XCTAssertGreaterThan(low,2.56)
      sags.insert(Int((low*1000).rounded()))
    }
    if RegionalAtlas.landscape {
      XCTAssertEqual(sags.count,Market.bays.count)
      XCTAssertLessThanOrEqual(west,2400)
      XCTAssertLessThanOrEqual(east,2400)
    }
  }

  func testRejectsMisregisteredPiecesAndRecoversAtBothHeroShops() throws {
    var kit = QuarterStreetscape()
    let silk = origin(2)
    kit.regionalArcadeCraft(silk,index:-1,roof:7.9)
    kit.regionalArcadeCraft(silk,index:Market.bays.count,roof:7.9)
    kit.regionalArcadeCraft(silk,index:3,roof:6.8)
    kit.regionalArcadeCraft(silk,index:2,roof:.nan)
    kit.regionalArcadeCraft(silk,index:2,roof:3.3)
    kit.regionalArcadeCraft(silk+[0,1,0],index:2,roof:7.9)
    kit.regionalArcadeCraft(silk+[0,0,1],index:2,roof:7.9)
    kit.regionalArcadeCraft([silk.x,.infinity,silk.z],index:2,roof:7.9)
    XCTAssertTrue(kit.batches.isEmpty)
    guard RegionalAtlas.landscape else { return }
    for index in [2,3] {
      let base = origin(index)
      kit.regionalArcadeCraft(base,index:index,roof:index == 2 ? 7.9 : 6.8)
      let attachment = try XCTUnwrap(kit.batches[.painted]?.last)
      var west = QuarterStreetscape()
      west.coastMarket(.init(20,16))
      XCTAssertTrue(west.batches[.painted,default:[]].contains {
        $0.p == attachment.p && $0.tint == attachment.tint
      })
    }
  }
}
