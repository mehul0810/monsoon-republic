import AegisCore
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalMarketFoliageTests: XCTestCase {
  func testTheShopfrontUsesConnectedRibsAndSeparateLeaflets() throws {
    try XCTSkipUnless(RegionalAtlas.landscape, "Requires MR_LANDSCAPE=1")
    typealias Market = RegionalAtlas.CoastMarket
    var checked = 0
    for cell in [20,21] {
      let sector = RegionalAtlas.Sector(cell,16)
      var kit = QuarterStreetscape()
      kit.coastMarket(sector)
      let leaves = try XCTUnwrap(kit.batches[.districtLeaf])
      var offset = 0
      for (index,x) in Market.bays.enumerated() where
        x >= sector.lower.x && x < sector.lower.x+RegionalAtlas.sectorSize {
        let ground = RegionalAtlas.surface([x,Market.planter])
        let scatter = ProgressiveScatter2D(seed:UInt64(index)+200)
        let tilt = scatter.point(at:0)-SIMD2<Float>(repeating:0.5)
        let center = SIMD2(x+tilt.x*0.78,Market.planter+0.2+tilt.y*0.34)
        let height = ground+(Float(index*7%5)*0.62+4.6)
        let crown = V4(center.x,height,center.y,1)
        let palm = leaves[offset..<(offset+2160)]
        XCTAssertTrue(palm.allSatisfy { v in
          let wind = v.uv.y*v.uv.y
          let p = SIMD2(v.p.x,v.p.z)
          return v.n.y>0 && abs(simd_length(v.n)-1)<0.001 &&
            (0...1).contains(v.uv.x) && (0...1).contains(v.uv.y) &&
            simd_distance(p,center)+0.151*wind < 3.65 &&
            v.p.z-0.056*wind > 283 && v.p.y-ground > 2.7
        })
        var tips = Set<V4>()
        for j in 0..<18 {
          let rib = offset+j*120
          XCTAssertEqual(leaves[rib].p,crown)
          XCTAssertEqual(leaves[rib].uv.y,0)
          let end = leaves[rib+115]
          XCTAssertEqual(end.uv.y,1)
          if j == 0 { XCTAssertGreaterThan(end.p.y,height+1.7) }
          if j == 17 { XCTAssertLessThan(end.p.y,height-1.4) }
          for k in 0..<20 {
            let at = rib+6*k
            let a = leaves[at], b = leaves[at+1]
            XCTAssertEqual(a.p,leaves[at+4].p)
            XCTAssertEqual(b.p,leaves[at+3].p)
            XCTAssertGreaterThan(b.uv.y,a.uv.y)
            if k < 19 { XCTAssertEqual(b.p,leaves[at+6].p) }
            for i in [at,at+3] {
              let p = leaves[i].p, q = leaves[i+1].p, tip = leaves[i+2]
              XCTAssertTrue(tips.insert(tip.p).inserted)
              XCTAssertEqual(tip.uv.x,i == at ? 0 : 1)
              XCTAssertLessThan(tip.p.y,(p.y+q.y)*0.5)
              let left = q-p, right = tip.p-p
              XCTAssertGreaterThan(left.z*right.x-left.x*right.z,0)
            }
          }
        }
        XCTAssertEqual(tips.count,18*40)
        offset += 2160+2016
        checked += 1
      }
      XCTAssertEqual(offset,leaves.count)
      let vertices = QuarterStreetscape(region:sector).batches.values.reduce(0) { $0+$1.count }
      XCTAssertLessThanOrEqual(vertices*MemoryLayout<QuarterVertex>.stride,8 << 20)
    }
    XCTAssertEqual(checked,8)
  }
}
