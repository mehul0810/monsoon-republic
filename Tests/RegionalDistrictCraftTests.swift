import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class RegionalDistrictCraftTests: XCTestCase {
  func testForecourtsFollowTheWalkingMeshAndBelongToTheirHosts() throws {
    var hosts = 0, total = 0
    var expected = [RegionalAtlas.Sector:[V4:Int]]()
    for site in RegionalAtlas.sites {
      var additions = QuarterStreetscape()
      additions.districtApron(site)
      if additions.batches.isEmpty { continue }
      hosts += 1
      let cell = (site.center-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
      let owner = RegionalAtlas.Sector(Int(cell.x),Int(cell.y))
      let paint = try XCTUnwrap(additions.batches[.marking])
      XCTAssertGreaterThan(paint.count,300)
      func crossing(_ p: SIMD2<Float>) -> Bool {
        site.kind == .station && (727...734).contains(p.x) && (-1249 ... -1240).contains(p.y)
      }
      var zebraCount = 0
      for v in paint {
        let p = SIMD2(v.p.x,v.p.z)
        XCTAssertGreaterThan(v.n.y,0)
        let lift: Float = crossing(p) ? 0.039 : 0.019
        if crossing(p) { zebraCount += 1 }
        XCTAssertEqual(v.p.y,RegionalAtlas.meshGround(p)+lift,accuracy:0.0001)
        expected[owner,default:[:]][v.p,default:0] += 1
      }
      XCTAssertEqual(zebraCount, site.kind == .station ? 11*5*6 : 0)
      for vertices in additions.batches.values {
        total += vertices.count
        let bad = vertices.first { v in
          let p = SIMD2(v.p.x,v.p.z)
          guard abs(simd_length(v.n)-1)<0.001, v.p.y.isFinite else { return true }
          if site.bounds.contains(p,margin:0.25) { return false }
          let level = v.p.y-RegionalAtlas.meshGround(p)
          if abs(p.y-RegionalAtlas.sangamRailZ)<2.18 { return RegionalAtlas.sangamCrossing.contains(p,margin:1) }
          return level > (crossing(p) ? 0.041 : 0.021) && level <= 2.4
        }
        if let bad {
          XCTFail("Unexpected apron vertex \(bad.p) with normal \(bad.n) at \(site.center)")
        }
      }
    }
    XCTAssertEqual(hosts,RegionalAtlas.landscape || !RegionalAtlas.rebuilt ? 4 : 0)
    XCTAssertLessThanOrEqual(total,12_000)
    for (owner,points) in expected {
      let mesh = QuarterStreetscape(region:owner)
      var observed = [V4:Int]()
      for v in mesh.batches[.marking,default:[]] where points[v.p] != nil {
        observed[v.p,default:0] += 1
      }
      XCTAssertEqual(observed,points)
    }
  }

  func testStationPavingMeetsBothEndsWithoutCuttingThroughPaint() throws {
    let station = try XCTUnwrap(RegionalAtlas.sites.first { $0.kind == .station })
    var apron = QuarterStreetscape(), path = QuarterStreetscape()
    apron.districtApron(station)
    let cell = (station.center-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
    path.appendFootways(RegionalAtlas.Sector(Int(cell.x),Int(cell.y)))
    let cement = try XCTUnwrap(path.batches[.cement])
    // Check the projected triangles, including narrow edge overlaps which
    // can be invisible at their centroids. The station lies in one sector.
    let triangles = stride(from:0,to:cement.count,by:3).map { i in
      (i..<(i+3)).map { SIMD2(cement[$0].p.x,cement[$0].p.z) }
    }
    func paved(_ p: SIMD2<Float>) -> Bool {
      triangles.contains { t in
        (0..<3).allSatisfy { i in
          let edge = t[(i+1)%3]-t[i], d = p-t[i]
          return edge.x*d.y-edge.y*d.x <= 0
        }
      }
    }
    XCTAssertTrue(paved([728.75,-1248.42]))
    XCTAssertTrue(paved([730.4,-1240.23]))
    guard RegionalAtlas.landscape || !RegionalAtlas.rebuilt else {
      XCTAssertTrue(paved([730,-1241]))
      return
    }
    let paint = try XCTUnwrap(apron.batches[.marking])
    var count = 0
    for i in stride(from:0,to:paint.count,by:3) {
      let p = paint[i].p
      guard (727...734).contains(p.x), (-1249 ... -1240).contains(p.z) else { continue }
      count += 1
      let q = paint[i+1].p, r = paint[i+2].p
      let lo = SIMD2(min(p.x,q.x,r.x),min(p.z,q.z,r.z))
      let hi = SIMD2(max(p.x,q.x,r.x),max(p.z,q.z,r.z))
      // Each pair of paint triangles fills the same axis-aligned rectangle.
      // Even the envelope of a paving triangle must clear it in X or Z.
      XCTAssertFalse(triangles.contains { t in
        max(t[0].x,t[1].x,t[2].x) > lo.x && min(t[0].x,t[1].x,t[2].x) < hi.x &&
          max(t[0].y,t[1].y,t[2].y) > lo.y && min(t[0].y,t[1].y,t[2].y) < hi.y
      }, "Footway intrudes into station paint \(lo) … \(hi)")
    }
    XCTAssertEqual(count,11*5*2)
  }

  func testFreightRibsMeetThePitchedRoofAndStayOutsideLoadingLanes() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    let site = try XCTUnwrap(RegionalAtlas.sites.first { $0.kind == .warehouse && $0.center.x == 1881 })
    var yard = QuarterStreetscape()
    yard.districtApron(site)
    let metal = try XCTUnwrap(yard.batches[.metal])
    let ridge = RegionalAtlas.ground(site.center)+site.height+3
    // Restrict the measurement to both corners of the 10 cm ribs.
    // The 4.21 m monitor body is intentionally lower than the roof.
    let ribs = metal.filter { v in
      let x = abs(v.p.x-site.center.x)
      return (abs(x-2.07)<0.001 || abs(x-2.17)<0.001) && v.p.y > ridge
    }
    XCTAssertEqual(Set(ribs.map { $0.p.x }).count,4)
    XCTAssertEqual(Set(ribs.map { $0.p.z }).count,18)
    for v in ribs {
      let offset = abs(v.p.x-site.center.x)
      let cap = ridge+1.68-0.76*offset/2.63
      XCTAssertGreaterThanOrEqual(v.p.y,cap)
      XCTAssertLessThan(v.p.y-cap,0.04)
    }
    let tyres = try XCTUnwrap(yard.batches[.cement])
    for v in tyres {
      let local = v.p.x-site.center.x
      let lane = abs(local-10*(local/10).rounded())
      XCTAssertLessThan(lane,1.4)
    }
  }

  func testFortOrnamentAndRefugePaintRespectTheirReservations() throws {
    var fort = QuarterStreetscape(), refuge = QuarterStreetscape()
    fort.districtHillside()
    refuge.pierYards()
    guard RegionalAtlas.landscape else {
      XCTAssertTrue(fort.batches.isEmpty && refuge.batches.isEmpty)
      return
    }
    let facade = fort.batches.values.flatMap { $0 }
    let paint = try XCTUnwrap(refuge.batches[.marking])
    XCTAssertGreaterThan(facade.count,1_000)
    XCTAssertGreaterThan(paint.count,1_000)
    XCTAssertLessThanOrEqual(paint.count+facade.count,9_000)
    for v in paint {
      let p = SIMD2(v.p.x,v.p.z)
      XCTAssertFalse(RegionalFlyover.blocked(p,radius:0.29))
      XCTAssertEqual(v.p.y,RegionalAtlas.meshGround(p)+0.019,accuracy:0.0001)
    }
    for v in facade {
      XCTAssertEqual(simd_length(v.n),1,accuracy:0.001)
      let p = SIMD2(v.p.x,v.p.z)
      XCTAssertLessThan(simd_distance(p,RegionalLandmarkPlan.summit),100)
      if !RegionalLandmarkPlan.blocked(p,radius:0.29) {
        XCTAssertGreaterThan(v.p.y-RegionalAtlas.meshGround(p),2.4)
      }
    }
  }
}
