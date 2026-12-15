import AegisCore
import MonsoonWorld
import simd
import XCTest

@testable import MonsoonApplication

final class TeaArchitectureTests: XCTestCase {
  func testShopJoineryLeavesEntranceDaylightAndWalkingSpaceClear() throws {
    let layout = try DistrictLayout.loadQuarterFixture()
    let room = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
    var kit = QuarterStreetscape()
    kit.teaArchitecture(room)
    let vertices = kit.batches.values.flatMap { $0 }
    XCTAssertGreaterThan(vertices.count, 0)
    XCTAssertLessThanOrEqual(vertices.count, 18_000)
    print("Tea architecture vertices", vertices.count)
    let front = room.bounds.lower.x
    let inset = StreetInterior.wallThickness
    for batch in kit.batches.values {
      XCTAssertTrue(batch.count.isMultiple(of: 3))
      for start in stride(from: 0, to: batch.count - 2, by: 3) {
        var low = V3(repeating: .infinity)
        var high = -low
        for vertex in batch[start...start+2] {
          let p = V3(vertex.p.x,vertex.p.y,vertex.p.z)
          XCTAssertEqual(simd_length(vertex.n), 1, accuracy: 0.0001)
          low = simd_min(low,p)
          high = simd_max(high,p)
        }
        XCTAssertGreaterThanOrEqual(low.y, 0.038)
        XCTAssertLessThanOrEqual(high.y, 3.402)
        if low.x <= front + inset {
          if low.y < VarshaTeaApertures.doorwayTop {
            XCTAssertTrue(high.z <= room.doorway.lower.y || low.z >= room.doorway.upper.y)
          }
          if high.y > VarshaTeaApertures.wallBottom && low.y < VarshaTeaApertures.wallTop {
            for bay in VarshaTeaApertures.displayBays(in:room) {
              XCTAssertTrue(high.z <= bay.center - bay.width/2 || low.z >= bay.center + bay.width/2)
            }
          }
        }
        if low.y < 2.8 {
          let besideWall = high.z <= room.bounds.lower.y + inset + 0.028 ||
            low.z >= room.bounds.upper.y - inset - 0.028
          XCTAssertTrue(high.x <= front + 0.01 || besideWall)
        }
        // Test whole triangle spans so a long strip crossing the menu
        // cannot pass just because its end points are beyond the board.
        if high.z >= room.bounds.upper.y - inset - 0.028 &&
           high.y > 1.615 && low.y < 2.675 {
          XCTAssertTrue(high.x <= 13.045 || low.x >= 16.055)
        }
        // The pendant is the lowest central fixture.
        if high.y > 2.70 && low.z < 7.7 && high.z > 6.3 {
          XCTAssertTrue(low.x >= 16.40 || high.x <= 16.10)
        }
      }
    }
  }
}
