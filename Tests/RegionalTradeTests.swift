import MonsoonWorld
import simd
import XCTest

@testable import MonsoonApplication

final class RegionalTradeTests: XCTestCase {
  // Keep the aggregate art checks independent of its runtime sector partition.
  private func tradeArt() -> QuarterStreetscape {
    var kit = QuarterStreetscape()
    if let train = RegionalAtlas.sangamTrain {
      kit.sangamLocal(at:(train.lower+train.upper)*0.5)
    }
    if RegionalAtlas.landscape {
      kit.fortGallery()
      for site in RegionalAtlas.sites { kit.tradeAttachments(site) }
    }
    return kit
  }

  func testTradeIsBoundedAndOnlyInTheRegionalLandscape() throws {
    let kit = tradeArt()
    guard RegionalAtlas.landscape else {
      XCTAssertTrue(kit.batches.isEmpty)
      XCTAssertNil(RegionalAtlas.sangamTrain)
      let siding = QuarterStreetscape(region:.init(18,8))
      XCTAssertFalse(siding.batches[.cabinGlass,default:[]].contains {
        abs($0.p.z-RegionalAtlas.sangamRailZ)<2
      })
      return
    }
    let vertices = kit.batches.values.flatMap { $0 }
    XCTAssertLessThanOrEqual(vertices.count,36_000)
    print("Regional trade vertices",vertices.count)
    for batch in kit.batches.values {
      XCTAssertTrue(batch.count.isMultiple(of:3))
      for v in batch {
        XCTAssertTrue(v.p.x.isFinite && v.p.y.isFinite && v.p.z.isFinite)
        XCTAssertEqual(simd_length(v.n),1,accuracy:0.0001)
        XCTAssertTrue(RegionalAtlas.bounds.contains([v.p.x,v.p.z]))
      }
    }
    let slopes = vertices.filter { $0.p.x < -2200 && $0.n.y > 0.52 && $0.n.y < 0.99 }
    XCTAssertFalse(slopes.isEmpty,"The returning wall should carry pitched market roofs")
    let painted = try XCTUnwrap(kit.batches[.painted])
    XCTAssertTrue(painted.contains { $0.p.x > 1980 && $0.p.z > 440 && $0.p.y > 8 })
    XCTAssertTrue(painted.contains { abs($0.p.x-720)<20 && $0.p.z > -1252 })
  }

  func testTrainFitsBetweenWalkingLanesAndOnRailHeads() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    let kit = tradeArt()
    let z = RegionalAtlas.sangamRailZ
    let vertices = kit.batches.values.flatMap { $0 }
    let train = vertices.filter { abs($0.p.z-z)<2 && $0.p.x<680 }
    let bounds = try XCTUnwrap(RegionalAtlas.sangamTrain)
    XCTAssertTrue(train.allSatisfy { bounds.contains([$0.p.x,$0.p.z]) })
    let west = try XCTUnwrap(train.map { $0.p.x }.min())
    let east = try XCTUnwrap(train.map { $0.p.x }.max())
    XCTAssertGreaterThan(east-west,23)
    for route in RegionalFootways.routes {
      for (a,b) in zip(route.points,route.points.dropFirst()) {
        // Expand the complete car footprint by the width of the paved path.
        if max(a.y,b.y)<z-2.4 || min(a.y,b.y)>z+2.4 { continue }
        XCTAssertTrue(max(a.x,b.x)<west-0.8 || min(a.x,b.x)>east+0.8,route.name)
      }
    }
    let crossing = RegionalAtlas.sangamCrossing
    XCTAssertFalse(vertices.contains { crossing.contains([$0.p.x,$0.p.z],margin:1) })
    let mid = ((west+east)*0.5).rounded()
    for dx: Float in [-10,-2,2,10] {
      let x = mid+dx
      let rail = RegionalAtlas.meshGround([x,z])+0.335
      for offset in RegionalAtlas.sangamRailOffsets {
        let wheel = train.filter { abs($0.p.x-x)<0.48 && abs($0.p.z-z-offset)<0.02 }
        XCTAssertEqual(try XCTUnwrap(wheel.map { $0.p.y }.min()),rail,accuracy:0.025)
      }
    }
  }

  func testStreamedDetailsBelongOnlyToTheirHosts() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    typealias Sector = RegionalAtlas.Sector
    func owner(_ p: SIMD2<Float>) -> Sector {
      let cell = (p-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
      return Sector(Int(cell.x),Int(cell.y))
    }
    // Track exact vertex multiplicities to catch both omissions and duplicate
    // attachments. All warehouse hoists project into a different sector.
    struct Key: Hashable {
      let finish: QuarterStreetscape.Finish
      let p, tint: SIMD4<Float>
    }
    var expected = [Sector:[Key:Int]]()
    var all = Set<Key>()
    var sectors = Set<Sector>()
    func record(_ art: QuarterStreetscape, host: Sector) {
      sectors.insert(host)
      var counts = expected[host,default:[:]]
      for (finish,vertices) in art.batches {
        for v in vertices {
          let key = Key(finish:finish,p:v.p,tint:v.tint)
          all.insert(key)
          counts[key,default:0] += 1
          sectors.insert(owner([v.p.x,v.p.z]))
        }
      }
      expected[host] = counts
    }
    let train = try XCTUnwrap(RegionalAtlas.sangamTrain)
    XCTAssertEqual(owner(train.lower),owner(train.upper))
    var cars = QuarterStreetscape()
    cars.sangamLocal(at:(train.lower+train.upper)*0.5)
    record(cars,host:owner(train.lower))
    var hosts = 0
    for site in RegionalAtlas.sites {
      var art = QuarterStreetscape()
      art.tradeAttachments(site)
      if art.batches.isEmpty { continue }
      hosts += 1
      record(art,host:owner(site.center))
    }
    XCTAssertEqual(hosts,7) // Station, three pedestal cranes, three sheds.
    XCTAssertTrue(sectors.contains(Sector(24,16)))
    func matches(_ kit: QuarterStreetscape) -> [Key:Int] {
      var counts = [Key:Int]()
      for (finish,vertices) in kit.batches where finish != .distantLand {
        for v in vertices {
          let key = Key(finish:finish,p:v.p,tint:v.tint)
          if all.contains(key) { counts[key,default:0] += 1 }
        }
      }
      return counts
    }
    let backdrop = QuarterStreetscape.regionalBackdrop()
    XCTAssertTrue(matches(backdrop).isEmpty)
    var gallery = QuarterStreetscape()
    gallery.fortGallery()
    let roof = try XCTUnwrap(gallery.batches[.painted]?.first)
    XCTAssertTrue(backdrop.batches[.painted,default:[]].contains { $0.p == roof.p && $0.tint == roof.tint })
    for sector in sectors {
      let kit = QuarterStreetscape(region:sector)
      let count = kit.batches.values.reduce(0) { $0+$1.count }
      XCTAssertLessThanOrEqual(count*MemoryLayout<QuarterVertex>.stride,RegionalGroundWindow<Int>.sectorBytes)
      XCTAssertTrue(matches(kit) == expected[sector,default:[:]],"Attachment mismatch in \(sector)")
    }
  }

  func testParkedTrainBlocksBothMovementPathsButLeavesTheFootwayClear() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    let bounds = try XCTUnwrap(RegionalAtlas.sangamTrain)
    let layout = try DistrictLayout.loadRegion()
    XCTAssertTrue(layout.pedestrianObstacles.contains(bounds))
    XCTAssertEqual(layout.buildings.filter { $0 == bounds }.count,1)
    let a = bounds.lower, b = bounds.upper
    let center = (a+b)*0.5
    XCTAssertEqual(center.y,RegionalAtlas.sangamRailZ)
    for p in [center,a,b,SIMD2(a.x,b.y),SIMD2(b.x,a.y)] {
      XCTAssertFalse(RegionalAtlas.passable(p,radius:0))
    }
    XCTAssertFalse(RegionalAtlas.passable([center.x,b.y+0.2],radius:0.28))
    for x in stride(from:a.x-1,through:b.x+1,by:0.5) {
      let point = SIMD2<Float>(x,-1275)
      XCTAssertFalse(bounds.contains(point,margin:0.8))
      XCTAssertTrue(RegionalAtlas.passable(point,radius:0.28))
    }
  }
}
