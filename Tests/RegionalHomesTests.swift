import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class RegionalHomesTests: XCTestCase {
  func testHomeShellAndLevelFloor() {
    for home in RegionalHomes.homes {
      let site = RegionalAtlas.sites[home.siteIndex]
      var mesh = QuarterStreetscape()
      mesh.regionalHome(home, site: site)
      let floor = mesh.batches[.cement, default: []].filter { $0.n.y > 0.99 }
      XCTAssertGreaterThanOrEqual(floor.filter { abs($0.p.y - home.floorY) < 0.001 }.count, 6, home.id)
      for v in floor where home.ramp.contains([v.p.x, v.p.z], margin: -0.001) {
        XCTAssertEqual(v.p.y, (RegionalHomes.floor(at: [v.p.x, v.p.z]) ?? 0) + 0.004, accuracy: 0.002, home.id)
      }
      XCTAssertGreaterThanOrEqual(mesh.batches[.firedBrick, default: []].count, 5 * 36, home.id)
      XCTAssertFalse(mesh.batches[.metal, default: []].isEmpty, home.id)
      XCTAssertEqual(QuarterSession.floor(at: home.entry), home.floorY, accuracy: 0.001)
      XCTAssertEqual(QuarterSession.floor(at: home.aisle), home.floorY, accuracy: 0.001)
      var terrainHigh = -Float.greatestFiniteMagnitude
      for x in stride(from: site.bounds.lower.x, through: site.bounds.upper.x, by: 2.5) {
        for z in stride(from: site.bounds.lower.y, through: site.bounds.upper.y, by: 2.5) {
          terrainHigh = max(terrainHigh, RegionalAtlas.meshGround([x,z]))
        }
      }
      print("Regional home \(home.id) roof over sampled ground \(home.floorY + site.height - terrainHigh) m")
      XCTAssertGreaterThan(home.floorY + site.height - terrainHigh, 0.2, home.id)
    }
  }

  func testTerrainDoesNotCoverHomeFloors() {
    let sectors = Set(RegionalHomes.homes.flatMap { home -> [RegionalAtlas.Sector] in
      let b = home.interior.bounds
      return [b.lower, [b.lower.x,b.upper.y], [b.upper.x,b.lower.y], b.upper].map { p in
        let cell = (p - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
        return RegionalAtlas.Sector(Int(floor(cell.x)), Int(floor(cell.y)))
      }
    })
    for sector in sectors {
      var mesh = QuarterStreetscape()
      mesh.appendTerrain(sector)
      let vertices = mesh.batches[.regionalGround, default: []]
      func intersects(_ triangle: [SIMD2<Float>], _ bounds: Bounds) -> Bool {
        let lo = bounds.lower + SIMD2<Float>(repeating: 0.002)
        let hi = bounds.upper - SIMD2<Float>(repeating: 0.002)
        let rectangle = [lo, SIMD2(hi.x,lo.y), hi, SIMD2(lo.x,hi.y)]
        let edges = zip(triangle, [triangle[1],triangle[2],triangle[0]]).map { $1 - $0 }
        let axes = [SIMD2<Float>(1,0), SIMD2<Float>(0,1)] + edges.map { SIMD2(-$0.y,$0.x) }
        return axes.allSatisfy { axis in
          let a = triangle.map { simd_dot($0,axis) }, b = rectangle.map { simd_dot($0,axis) }
          return a.max()! > b.min()! && b.max()! > a.min()!
        }
      }
      for i in stride(from: 0, to: vertices.count, by: 3) {
        let triangle = (i..<(i+3)).map { SIMD2(vertices[$0].p.x, vertices[$0].p.z) }
        for home in RegionalHomes.homes {
          XCTAssertFalse(intersects(triangle, home.interior.bounds), home.id)
          XCTAssertFalse(intersects(triangle, home.ramp), home.id)
        }
      }
    }
  }

  func testRegionalTerrainPassabilityWithinUnblockedHomes() throws {
    let layout = try DistrictLayout.loadRegion()
    for home in RegionalHomes.homes {
      let b = home.interior.bounds
      for x in stride(from: b.lower.x + 0.5, through: b.upper.x - 0.5, by: 1) {
        for z in stride(from: b.lower.y + 0.5, through: b.upper.y - 0.5, by: 1) {
          let p = SIMD2<Float>(x,z)
          if !layout.pedestrianObstacles.contains(where: { $0.contains(p, margin: 0.28) }) {
            XCTAssertTrue(RegionalAtlas.passable(p, radius: 0.28), "\(home.id) at \(p)")
          }
        }
      }
    }
  }

  func testRegistryBoundsAndWalkingThresholds() throws {
    let layout = try DistrictLayout.loadRegion()
    XCTAssertEqual(RegionalHomes.homes.count, 20)
    XCTAssertEqual(Set(RegionalHomes.homes.map(\.id)).count, 20)
    for home in RegionalHomes.homes {
      let site = RegionalAtlas.sites[home.siteIndex], room = home.interior
      XCTAssertEqual(room.bounds, site.bounds, home.id)
      XCTAssertTrue(layout.buildings.contains(site.bounds), home.id) // cars retain the closed site footprint
      XCTAssertEqual(home.household.count, 4, home.id)
      XCTAssertTrue(RegionalFootways.routes.contains { $0.points.last == home.outside }, "\(home.id) footway endpoint")
      XCTAssertEqual(home.householdPaths.count, 4, home.id)
      for point in [home.outside, home.entry, home.aisle] + home.household {
        XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(point, margin: 0.28) }, "\(home.id) point \(point)")
        XCTAssertTrue(RegionalAtlas.passable(point, radius: 0.28), "\(home.id) terrain at \(point)")
      }
      for (path, anchor) in zip(home.householdPaths, home.household) {
        XCTAssertEqual(path.last, anchor)
        for (a,b) in zip(path,path.dropFirst()) {
          for i in 0...10 {
            let p = simd_mix(a,b,SIMD2<Float>(repeating: Float(i)/10))
            XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p, margin: 0.28) }, "\(home.id) household path")
          }
        }
      }
      let outsideY = QuarterSession.floor(at: home.outside), insideY = QuarterSession.floor(at: home.entry)
      print("Regional home \(home.id) threshold y \(outsideY)→\(insideY), delta \(abs(outsideY-insideY))")
      XCTAssertLessThan(abs(outsideY-insideY), 0.5, home.id)
      XCTAssertEqual(insideY, home.floorY, accuracy: 0.001, home.id)
      // Seed immediately outside the real portal; then enter only with the
      // normal fixed-step movement control, without changing the position.
      XCTAssertGreaterThan(RegionalHomes.doorwayHeight, 2.0, home.id)
      for offset: Float in [-0.60, 0, 0.60] {
        var s = QuarterSession(layout)
        s.scene.player.position = home.outside + [0,offset]
        let forward = room.facingNegativeX
        let key: UInt16 = forward ? 13 : 1
        s.input.key(key, pressed: true)
        for _ in 0..<240 where (forward ? 1 : -1) * (home.entry.x - s.scene.player.position.x) > 0.08 {
          s.advance(StreetSimulation.fixedStep)
        }
        s.input.key(key, pressed: false)
        XCTAssertLessThan(abs(s.scene.player.position.x-home.entry.x),0.14, "\(home.id) normal walk offset \(offset)")
      }
    }
  }
}
