import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class RegionalGroundWindowTests: XCTestCase {
  func testAllAuthoredGroundBatchesFit() {
    var largest = 0
    for z in 0..<20 {
      for x in 0..<30 {
        let kit = QuarterStreetscape(region: .init(x,z))
        let count = kit.batches.values.reduce(0) { $0 + $1.count }
        largest = max(largest, count * MemoryLayout<QuarterVertex>.stride)
      }
    }
    print("Largest of 600 ground batches", largest)
    XCTAssertGreaterThan(largest, 0)
    XCTAssertLessThanOrEqual(largest, RegionalGroundWindow<Int>.sectorBytes)
  }

  func testGroundRingRollbackReuseAndReturn() throws {
    enum Fault: Error { case upload }
    let west = RegionalAtlas.nearby([-1,0]), east = RegionalAtlas.nearby([1,0])
    var loads = 0
    func load(_ id: RegionalAtlas.Sector) -> RegionalAtlas.Sector { loads += 1; return id }
    let first = try RegionalGroundWindow<RegionalAtlas.Sector>().loading(west, upload: load)
    XCTAssertEqual(first.count, 25)
    XCTAssertEqual(loads, 25)
    XCTAssertThrowsError(try first.loading(east) { id in
      if id == east.last { throw Fault.upload }
      return load(id)
    }) { XCTAssertTrue($0 is Fault) }
    XCTAssertEqual(loads, 29)
    XCTAssertEqual(west.compactMap(first.payload), west)
    XCTAssertThrowsError(try first.loading(west + [east.last!], upload: load))
    XCTAssertThrowsError(try first.loading([west[0],west[0]], upload: load))
    XCTAssertEqual(loads, 29)
    let next = try first.loading(east, upload: load)
    XCTAssertEqual(loads, 34)
    XCTAssertEqual(east.compactMap(next.payload), east)
    XCTAssertNil(next.payload(west[0]))
    let back = try next.loading(west, upload: load)
    XCTAssertEqual(loads, 39)
    XCTAssertEqual(west.compactMap(back.payload), west)
  }

  func testRebasedCornersAcrossReturnAndFailedAdmission() throws {
    typealias Ring = RegionalGroundWindow<Int>
    let west = RegionalAtlas.nearby([-1, 0]), east = RegionalAtlas.nearby([1, 0])
    for distance: Double in [0, 1e12] {
      let base = try XCTUnwrap(WorldPosition(meters: [distance, 0, -distance]))
      var ring = Ring(base: base)
      for (sectors, x) in [(west, -1.25), (east, 1.25), (west, -1.25)] {
        ring = try ring.loading(sectors) { $0.x + 30 * $0.z }
        XCTAssertEqual(ring.count, 25)
        for id in sectors {
          let expected = SIMD3<Float>(Float(id.x * 200 - 3000) - Float(x), 0, Float(id.z * 200 - 3000))
          XCTAssertNil(ring.localCorner(id, near: [.nan, 0], limit: 600))
          XCTAssertNil(ring.localCorner(id, near: [x, 0], limit: 1))
          XCTAssertEqual(ring.localCorner(id, near: [x, 0], limit: 600), expected)
          XCTAssertEqual(ring.payload(id), id.x + 30 * id.z)
        }
      }
    }
    let lossy = Ring(base: try XCTUnwrap(WorldPosition(meters: [1e30, 0, 0])))
    XCTAssertThrowsError(try lossy.loading(west) { _ in XCTFail("unexpected upload"); return 0 })
  }
}
