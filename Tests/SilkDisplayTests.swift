import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class SilkDisplayTests: XCTestCase {
  func testPleatsHaveContinuousUVsNormalsAndClearance() throws {
    var kit = QuarterStreetscape()
    kit.brocade(.zero,facing:[0,0,1],width:0.58,height:1.2,amplitude:0.068,phase:0,pigment:[1,1,1])
    let vertices = try XCTUnwrap(kit.batches[.brocade])
    XCTAssertEqual(vertices.count,72)
    for v in vertices {
      XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
      XCTAssertTrue((0...1).contains(v.uv.x) && (0...1).contains(v.uv.y))
      XCTAssertLessThanOrEqual(abs(v.p.z),0.068)
      XCTAssertGreaterThan(v.n.z,0)
    }
    for j in 1..<12 {
      XCTAssertEqual(vertices[j*6].p,vertices[j*6-5].p)
      XCTAssertEqual(vertices[j*6].n,vertices[j*6-5].n)
    }
  }

  func testFasciaHasNoOverlappingBackingFace() throws {
    var kit = QuarterStreetscape()
    kit.silkSign(.zero)
    let face = try XCTUnwrap(kit.batches[.silkFascia])
    XCTAssertEqual(face.count,6)
    XCTAssertTrue(face.allSatisfy { $0.n.z > 0.99 })
    let depth = face[0].p.z
    let wood = try XCTUnwrap(kit.batches[.wood])
    func overlaps(_ a: V4, _ b: V4, _ c: V4) -> Bool {
      let lo = simd_min(a,simd_min(b,c)), hi = simd_max(a,simd_max(b,c))
      return lo.x < 1.28 && hi.x > -1.28 && lo.y < 4.07 && hi.y > 3.21 && hi.z >= depth-0.01
    }
    // A wide backing plate can span the lettering with all corners outside.
    XCTAssertTrue(overlaps([-1.32,3.18,depth,1],[1.32,3.18,depth,1],[1.32,4.10,depth,1]))
    for j in stride(from:0,to:wood.count,by:3) {
      XCTAssertFalse(overlaps(wood[j].p,wood[j+1].p,wood[j+2].p))
    }
  }

  func testOnlySilkShopGetsTheCustomDisplay() {
    for silk in [false,true] {
      var kit = QuarterStreetscape()
      kit.marketShop(.zero,roof:7,silk:silk)
      if silk && RegionalAtlas.CoastMarket.silkStudy {
        let cloth = kit.batches[.brocade,default:[]]
        XCTAssertEqual(cloth.count,29*72)
        for v in cloth where v.p.z > -0.4 {
          XCTAssertLessThan(v.p.z,-0.08)
          XCTAssertGreaterThan(abs(v.p.x),1.45)
        }
      } else {
        XCTAssertNil(kit.batches[.brocade])
      }
    }
  }
}
