import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalArchitectureTests: XCTestCase {
  func testStationWindowCoordinatesStayLocalToEachGlazedOpening() throws {
    var kit = QuarterStreetscape()
    kit.stationLight(at:[5.6,4.48,0],glass:[0.1,0.2,0.3],frame:[0,0,0])
    kit.stationBay(at:[5.6,0,0],index:1)
    kit.stationBay(at:.zero,index:0)
    let windows = try XCTUnwrap(kit.batches[.window])
    XCTAssertEqual(windows.count,18)
    for v in windows {
      XCTAssertTrue([2,3,4].contains(v.tint.w))
      let height: Float = v.tint.w == 2 ? 1.98 : v.tint.w == 3 ? 1.36 : 2.48
      XCTAssertEqual(v.n.z,1)
      XCTAssertEqual(v.p.x - v.uv.x,v.tint.w == 4 ? 0 : 5.6,accuracy:0.0001)
      XCTAssertEqual(abs(v.uv.x), v.tint.w == 2 ? 2.63 : 1.675)
      XCTAssertTrue(v.uv.y == 0 || v.uv.y == height)
    }
  }

  func testStandardStreetsStreamFurnishedTowersAndStationInBudget() throws {
    guard !RegionalAtlas.rebuilt else { return }
    var expected = [RegionalAtlas.Sector:Int]()
    var station: RegionalAtlas.Sector?
    for site in RegionalAtlas.sites {
      let index = (site.center-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
      let cell = RegionalAtlas.Sector(Int(index.x),Int(index.y))
      switch site.kind {
      case .tower: expected[cell,default:0] += 32*(min(16,Int(site.height/3.3))-1)
      case .station: station = cell
      default: break
      }
    }
    var rooms = 0, lamps = 0
    for (cell,count) in expected {
      let kit = QuarterStreetscape(region:cell)
      let panes = try XCTUnwrap(kit.batches[.apartmentWindow])
      XCTAssertEqual(panes.count,6*count)
      XCTAssertEqual(Set(panes.map { SIMD2($0.n.x,$0.n.z) }).count,4)
      let replay = QuarterStreetscape(region:cell)
      XCTAssertEqual(replay.batches[.apartmentWindow]?.map(\.tint),panes.map(\.tint))
      for i in stride(from:0,to:panes.count,by:6) {
        let style = Int(panes[i].tint.w)
        XCTAssertNotEqual(style & 0x10000,0)
        if style & 0x8000 != 0 { lamps += 1 }
        rooms += 1
      }
    }
    let terminal = QuarterStreetscape(region:try XCTUnwrap(station))
    XCTAssertGreaterThanOrEqual(terminal.batches[.lampDiffuser]?.count ?? 0,11*36)
    let bytes = terminal.batches.values.reduce(0) { $0+$1.count } * MemoryLayout<QuarterVertex>.stride
    XCTAssertLessThanOrEqual(bytes,RegionalGroundWindow<Int>.sectorBytes)
    XCTAssertGreaterThan(rooms,1_000)
    XCTAssertGreaterThan(lamps,0)
    XCTAssertLessThan(lamps,rooms)
    print("Coastal rooms",rooms,"evening lamps",lamps,"station sector bytes",bytes)
  }

  func testStationEnamelClearsItsBackingAcrossTheWholeName() throws {
    var kit = QuarterStreetscape()
    kit.stationBay(at:.zero,index:0)
    let frame = try XCTUnwrap(kit.batches[.metal]?.filter { $0.p.y > 4 })
    let backing = try XCTUnwrap(frame.map { $0.p.z }.max())
    let board = try XCTUnwrap(kit.batches[.painted]?.filter { $0.p.y > 4 })
    let enamel = try XCTUnwrap(board.map { $0.p.z }.min())
    let letters = board.filter { $0.p.z > enamel }
    XCTAssertGreaterThan(enamel-backing,0.12)
    let reach = try XCTUnwrap(frame.map { $0.p.x }.max())
    for v in board {
      // From either end of the taxi rank, the projected face must still
      // land inside the frame even at a 60-degree angle to the normal.
      XCTAssertLessThan(abs(v.p.x)+(v.p.z-backing)*sqrt(3),reach)
    }
    XCTAssertTrue(letters.allSatisfy { $0.p.z-enamel > 0.12 })
    XCTAssertTrue(letters.contains { $0.p.x > 3.6 })
    XCTAssertTrue(letters.contains { $0.p.x < -3.6 })
  }

  func testRegionFittingsRemainWithinFacadeAndSectorBudgets() throws {
    var bySector = [RegionalAtlas.Sector:Int]()
    var towers = 0, sheds = 0, stations = 0
    for site in RegionalAtlas.sites {
      var kit = QuarterStreetscape()
      kit.regionalArchitecture(site)
      let count = kit.batches.values.reduce(0) { $0+$1.count }
      switch site.kind {
      case .tower:
        towers += 1
        XCTAssertGreaterThan(count,4_000)
        XCTAssertNotNil(kit.batches[.castConcrete])
      case .warehouse:
        sheds += 1
        XCTAssertGreaterThan(count,6_000)
        XCTAssertNotNil(kit.batches[.painted])
      case .station:
        stations += 1
        XCTAssertEqual(kit.batches[.lampDiffuser]?.count,11*36)
      default:
        XCTAssertEqual(count,0)
        continue
      }
      XCTAssertNotNil(kit.batches[.window])
      XCTAssertLessThanOrEqual(count,12_000)
      let index = (site.center-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
      bySector[RegionalAtlas.Sector(Int(index.x),Int(index.y)),default:0] += count
      let grade = RegionalAtlas.ground(site.center)
      let half = (site.bounds.upper-site.bounds.lower)/2
      for batch in kit.batches.values {
        XCTAssertTrue(batch.count.isMultiple(of:3))
        for v in batch {
          let delta = abs(SIMD2(v.p.x,v.p.z)-site.center)-half
          let y = v.p.y-grade
          XCTAssertTrue(y.isFinite && y >= -0.01 && y <= site.height+8.1)
          XCTAssertEqual(simd_length(SIMD3(v.n.x,v.n.y,v.n.z)),1,accuracy:0.001)
          // Projecting canopies must keep the walkable approach clear.
          XCTAssertLessThanOrEqual(delta.x,y < 2.4 ? 0.25 : 1)
          XCTAssertLessThanOrEqual(delta.y,y < 2.4 ? 0.25 : 4.5)
        }
      }
    }
    XCTAssertEqual(towers,8)
    XCTAssertEqual(sheds,8)
    XCTAssertEqual(stations,1)
    XCTAssertLessThanOrEqual(try XCTUnwrap(bySector.values.max()),52_000)
  }
}
