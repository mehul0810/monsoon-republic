import AegisCore
import AppKit
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class DenseCoastTests: XCTestCase {
  func testHorizonIndicesPreserveTriangleOrderAndPackedSeams() throws {
    let v = QuarterVertex([3,2,7],[0,1,0],[0,0],[0.1,0.2,0.3])
    var sea = v, packed = v, otherNormal = v, shaded = v
    sea.uv.x = -1
    packed.uv.w = -0.0
    otherNormal.n.z = 0.1
    shaded.tint.x = 0.4
    let test = [v,sea,packed,v,otherNormal,shaded]
    let batch = try XCTUnwrap(HorizonBatch(test))
    XCTAssertEqual(batch.indices,[0,1,2,0,3,4])
    let restored = batch.indices.map { batch.vertices[Int($0)] }
    XCTAssertEqual(test.withUnsafeBytes { Array($0) },restored.withUnsafeBytes { Array($0) })
    XCTAssertNil(HorizonBatch([]))
    XCTAssertNil(HorizonBatch([v,v]))
    XCTAssertNil(HorizonBatch([v,sea,shaded]))
    XCTAssertNil(HorizonBatch(Array(repeating:v,count:HorizonBatch.cap+3)))
    XCTAssertNotNil(HorizonBatch(Array(repeating:v,count:HorizonBatch.cap)))
  }

  func testLegacyAndCompactLayout() throws {
    let layout = try DistrictLayout.loadRegion()
    XCTAssertEqual(layout.footprint, Bounds([-3000,-3000],[3000,1000]))
    let s = QuarterSession(layout)
    if !DenseCoast.enabled {
      XCTAssertTrue(DenseCoast.buildings.isEmpty)
      XCTAssertEqual(s.playableBounds, RegionalAtlas.bounds)
      XCTAssertEqual(layout.playerStart, try DistrictLayout.loadQuarter().playerStart)
      return
    }
    XCTAssertEqual(s.playableBounds.upper-s.playableBounds.lower, [2000,2000])
    XCTAssertEqual(DenseCoast.neighborhood.upper-DenseCoast.neighborhood.lower, [250,250])
    XCTAssertEqual(s.scene.player.position, DenseCoast.start)
    XCTAssertEqual(s.scene.car.position, DenseCoast.vehicle)
    let markers = TravelDestination.coastLocations(for:s)
    XCTAssertTrue(markers.contains { $0.id == TravelDestination.parkedCarID })
    XCTAssertTrue(markers.contains { $0.name == "Sagar Harbour" })
    XCTAssertTrue(markers.contains { $0.name == "Sangam Rail Town" })
    XCTAssertTrue(markers.allSatisfy { s.playableBounds.contains($0.point) })
    XCTAssertTrue(TravelDestination.coastRoute([DenseCoast.start,[0,0],DenseCoast.vehicle]).isEmpty)
    let car = try XCTUnwrap(markers.first { $0.id == TravelDestination.parkedCarID })
    let route = TravelGuidance(destination:car,path:[])
    XCTAssertFalse(route.hint(at:car.point+[0,1.5],driving:false).contains("Arrived"))
    XCTAssertTrue(route.hint(at:car.point,driving:false).contains("Arrived"))
    XCTAssertEqual(RegionalAtlas.nearby([1400,-400]).count,25)
    XCTAssertEqual(RegionalAtlas.nearby(DenseCoast.start).count,20)
    XCTAssertEqual(RegionalAtlas.nearby(DenseCoast.bounds.lower).count,9)
    var cells = Set<RegionalAtlas.Sector>()
    for z in 0...10 {
      for x in 0...10 {
        let p = s.playableBounds.lower + SIMD2(Float(x),Float(z))*200
        let window = RegionalAtlas.nearby(p)
        XCTAssertEqual(Set(window).count,window.count)
        XCTAssertTrue((9...25).contains(window.count))
        cells.formUnion(window)
      }
    }
    XCTAssertEqual(cells.count,100)
    for c in cells {
      XCTAssertTrue(s.playableBounds.contains(c.lower))
      XCTAssertTrue(s.playableBounds.contains(c.lower + 200))
    }
    for point: SIMD2<Float> in [[400,0],[2400,0],[1500,-1400],[1200,600]] {
      XCTAssertFalse(RegionalAtlas.passable(point,radius:0.28))
    }
  }

  @MainActor func testCompactMapSelection() throws {
    guard DenseCoast.enabled else { return }
    _ = NSApplication.shared
    let session = QuarterSession(try DistrictLayout.loadRegion())
    var destination: TravelGuidance?
    let panel = TravelMapPanel(session:session,guidance:nil,footways:nil,
      onClose:{},onPin:{destination = $0})
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:810,height:520),
                          styleMask:[.borderless],backing:.buffered,defer:false)
    window.contentView = panel
    func entries(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(entries) }
    let views = entries(panel)
    let picker = try XCTUnwrap(views.compactMap { $0 as? NSPopUpButton }.first)
    let scope = try XCTUnwrap(views.compactMap { $0 as? NSSegmentedControl }.first)
    XCTAssertTrue(panel.canvas.marketView)
    for choice in [0,1] {
      scope.selectedSegment = choice
      XCTAssertTrue(scope.sendAction(scope.action,to:scope.target))
      XCTAssertEqual(panel.canvas.marketView,choice == 1)
      XCTAssertEqual(picker.numberOfItems,panel.canvas.locations.count)
      let extent = choice == 1 ? DenseCoast.neighborhood : DenseCoast.bounds
      XCTAssertTrue(panel.canvas.locations.allSatisfy { extent.contains($0.point) })
      panel.layoutSubtreeIfNeeded()
      let rep = try XCTUnwrap(panel.bitmapImageRepForCachingDisplay(in:panel.bounds))
      panel.cacheDisplay(in:panel.bounds,to:rep)
      XCTAssertGreaterThan(rep.pixelsWide,0)
    }
    let index = try XCTUnwrap(panel.canvas.locations.firstIndex { $0.id == TravelDestination.parkedCarID })
    picker.selectItem(at:index)
    XCTAssertTrue(picker.sendAction(picker.action,to:picker.target))
    let button = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.title == "Set destination" })
    button.performClick(nil)
    XCTAssertEqual(destination?.destination.id,TravelDestination.parkedCarID)
  }

  func testFootprintsDoorsAndStreetClearance() throws {
    guard DenseCoast.enabled else { return }
    let layout = try DistrictLayout.loadRegion()
    let houses = DenseCoast.buildings
    XCTAssertTrue((35...51).contains(houses.count))
    XCTAssertEqual(Set(houses.map { $0.lot.id }).count, houses.count)
    XCTAssertEqual(Array(layout.buildings.suffix(houses.count)), houses.map { $0.lot.bounds })
    for b in houses {
      let lot = b.lot
      XCTAssertTrue(DenseCoast.neighborhood.contains(lot.bounds.lower))
      XCTAssertTrue(DenseCoast.neighborhood.contains(lot.bounds.upper))
      XCTAssertFalse(RegionalAtlas.passable(lot.center,radius:0.28))
      let door = lot.frontage + lot.front.outward * 1.8
      XCTAssertTrue(RegionalAtlas.passable(door,radius:0.28), "\(lot.id) at \(door)")
      XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(door,margin:0.28) })
      let overlaps = layout.buildings.filter { r in
        let delta = simd_min(lot.bounds.upper,r.upper)-simd_max(lot.bounds.lower,r.lower)
        return delta.x > 0 && delta.y > 0
      }
      XCTAssertEqual(overlaps,[lot.bounds])
    }
    func check(_ p: SIMD2<Float>, file:StaticString = #filePath, line:UInt = #line) {
      XCTAssertTrue(RegionalAtlas.passable(p,radius:1.2), "Road \(p)",file:file,line:line)
      XCTAssertFalse(layout.buildings.contains { $0.contains(p,margin:1.2) }, "Road \(p)",file:file,line:line)
    }
    for x in DenseCoast.lanes {
      for z in (x == 1106 ? 98 : 297)...369 { check([x,Float(z)]) }
    }
    for x in 1106...1293 { check([Float(x),297]); check([Float(x),369]) }
  }

  func testMeshOwnershipAndSpaceBudget() throws {
    guard DenseCoast.enabled else { return }
    var maxBytes = 0, total = 0
    for b in DenseCoast.buildings {
      var single = QuarterStreetscape()
      single.denseBuilding(b)
      let count = single.batches.values.reduce(0) { $0+$1.count }
      XCTAssertTrue((500...2000).contains(count))
      XCTAssertEqual(count % 3,0)
      total += count
      for batch in single.batches.values {
        XCTAssertTrue(batch.allSatisfy { v in (0..<3).allSatisfy { v.p[$0].isFinite && v.n[$0].isFinite } })
      }
    }
    let cells = Set(RegionalAtlas.nearby(DenseCoast.start) + RegionalAtlas.nearby([1167,199]))
    for cell in cells {
      let kit = QuarterStreetscape(region:cell)
      let bytes = kit.batches.values.reduce(0) { $0+$1.count } * MemoryLayout<QuarterVertex>.stride
      maxBytes = max(maxBytes,bytes)
      XCTAssertLessThanOrEqual(bytes,RegionalGroundWindow<Int>.sectorBytes,"\(cell)")
    }
    XCTAssertLessThan(RegionalRoofField.region().stamps,RegionalRoofField.maxStamps)
    print("Coast: \(DenseCoast.buildings.count) houses, \(total) vertices, peak sector \(maxBytes) bytes")
  }
}
