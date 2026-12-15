import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalMarketCraftTests: XCTestCase {
  func testTradeSignsClearTheWalkAndFaceBothApproaches() {
    typealias Market = RegionalAtlas.CoastMarket
    var stencils = Set<Set<SIMD2<Int>>>()
    for (index,x) in Market.bays.enumerated() {
      var kit = QuarterStreetscape()
      kit.marketCraft(x,index)
      let y = RegionalAtlas.surface([x,Market.front])
      let vertices = kit.batches.values.flatMap { $0 }
      XCTAssertLessThanOrEqual(vertices.count,5_400)
      XCTAssertTrue(vertices.allSatisfy {
        abs($0.p.x-x) <= 4.95 && $0.p.y-y >= 2.9 &&
          $0.p.z >= Market.front-8 && $0.p.z <= Market.front+3.2 &&
          abs(simd_length($0.n)-1) < 0.001
      })
      let roof = y+6.8+Float(index%3)*0.55
      XCTAssertTrue(vertices.contains { $0.p.y > roof+1.3 && $0.p.z < Market.front })
      let post = x + (index.isMultiple(of:2) ? Float(-4.67) : Float(4.67))
      var stencil = Set<SIMD2<Int>>()
      for hand: Float in [-1,1] {
        let face = kit.batches[.painted,default:[]].filter {
          abs(($0.p.x-post)*hand-0.062) < 0.001 && $0.p.z > Market.front+2
        }
        XCTAssertFalse(face.isEmpty)
        XCTAssertTrue(face.allSatisfy { hand*$0.n.x > 0.99 })
        let corners = Set(face.map { vertex -> SIMD2<Int> in
          let u = hand*(vertex.p.z-Market.front-2.595)
          let v = vertex.p.y-y-3.49
          return [Int((u/0.047).rounded()),Int((v/0.047).rounded())]
        })
        if hand < 0 { stencil = corners } else { XCTAssertEqual(stencil,corners) }
      }
      XCTAssertTrue(stencils.insert(stencil).inserted)
    }
  }

  func testInvalidBayDoesNotEmitGeometry() {
    var kit = QuarterStreetscape()
    kit.marketCraft(1145,-1)
    kit.marketCraft(1145,8)
    kit.marketCraft(.nan,0)
    kit.marketCraft(1145,1)
    XCTAssertTrue(kit.batches.isEmpty)
  }
}
