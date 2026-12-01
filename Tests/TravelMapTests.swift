import AegisCore
import AppKit
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class TravelMapTests: XCTestCase {
  func testWalkingGuidanceAdvancesAndReportsArrival() throws {
    let target = try XCTUnwrap(TravelDestination.city.first { $0.id == "city.tamarind-court" })
    let turn = target.point + SIMD2<Float>(10,0)
    var route = TravelGuidance(destination:target,path:[turn,target.point])
    route.update(at:turn)
    XCTAssertEqual(route.index,1)
    XCTAssertTrue(route.hint(at:turn,driving:false).contains("Path W"))
    XCTAssertTrue(route.hint(at:turn,driving:true).contains("Bearing W"))
    XCTAssertTrue(route.hint(at:target.point,driving:false).contains("Arrived"))
  }

  func testGuidedDistanceFollowsCornersAcrossNearbyFrontages() throws {
    let destination = try XCTUnwrap(TravelDestination.region.first { $0.id == RegionalShops.sangam.id })
    let p = destination.point
    let origin = p+[1,0]
    var guidance = TravelGuidance(destination:destination,path:[origin,origin+[0,8],p+[0,8],p])
    guidance.update(at:origin)
    XCTAssertTrue(guidance.hint(at:origin,driving:false).contains("17 m · Path S"))
    XCTAssertTrue(guidance.hint(at:p,driving:false).contains("Arrived"))
    for point in guidance.path.dropFirst() { guidance.update(at:point) }
    XCTAssertTrue(guidance.hint(at:p,driving:false).contains("Arrived"))
  }

  @MainActor func testBothNativeMapScalesAndKeyboardSelection() throws {
    _ = NSApplication.shared
    let session = QuarterSession(try DistrictLayout.loadRegion())
    var closed = false
    var pin: TravelGuidance?
    let panel = TravelMapPanel(session:session,guidance:nil,footways:CityFootways.shared,
      onClose:{closed = true},onPin:{pin = $0})
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:810,height:520),
                          styleMask:[.borderless],backing:.buffered,defer:false)
    window.contentView = panel
    func children(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(children) }
    let all = children(panel)
    let picker = try XCTUnwrap(all.compactMap { $0 as? NSPopUpButton }.first)
    XCTAssertEqual(picker.numberOfItems,TravelDestination.city.count)
    let index = try XCTUnwrap(TravelDestination.city.firstIndex { $0.id == "city.tamarind-court" })
    picker.selectItem(at:index)
    _ = picker.sendAction(picker.action,to:picker.target)
    XCTAssertEqual(panel.canvas.destination?.id,"city.tamarind-court")
    XCTAssertFalse(panel.canvas.route.isEmpty)
    let directory = ProcessInfo.processInfo.environment["MR_MAP_REVIEW"].map { URL(fileURLWithPath:$0) }
    if let directory { try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false) }
    func render(_ name: String) throws {
      panel.layoutSubtreeIfNeeded()
      let rep = try XCTUnwrap(panel.bitmapImageRepForCachingDisplay(in:panel.bounds))
      panel.cacheDisplay(in:panel.bounds,to:rep)
      XCTAssertGreaterThan(rep.pixelsWide,600)
      if let directory {
        try XCTUnwrap(rep.representation(using:.png,properties:[:])).write(to:directory.appendingPathComponent(name))
      }
    }
    try render("city.png")
    let set = try XCTUnwrap(all.compactMap { $0 as? NSButton }.first { $0.title == "Set destination" })
    set.performClick(nil)
    XCTAssertTrue(closed)
    XCTAssertEqual(pin?.destination.id,"city.tamarind-court")
    let scope = try XCTUnwrap(all.compactMap { $0 as? NSSegmentedControl }.first)
    scope.selectedSegment = TravelMapScale.region.rawValue
    _ = scope.sendAction(scope.action,to:scope.target)
    XCTAssertEqual(picker.numberOfItems,TravelDestination.region.count)
    try render("region.png")
    // Verify that the same keyboard-selectable map can pin a route from inside
    // a furnished flat, with the front door included in the guidance.
    var indoor = session
    let home = try XCTUnwrap(CityInteriors.rooms.first { $0.id == "city.north-terraces" })
    let start = try XCTUnwrap(home.household.last)
    indoor.scene.player.position = start
    let indoorPanel = TravelMapPanel(session:indoor,guidance:nil,footways:CityFootways.shared,
      onClose:{},onPin:{pin = $0})
    window.contentView = indoorPanel
    let controls = children(indoorPanel)
    let choices = try XCTUnwrap(controls.compactMap { $0 as? NSPopUpButton }.first)
    let shopIndex = try XCTUnwrap(TravelDestination.city.firstIndex { $0.id == "city.north-iron-market" })
    choices.selectItem(at:shopIndex)
    _ = choices.sendAction(choices.action,to:choices.target)
    XCTAssertEqual(indoorPanel.canvas.route.first,start)
    XCTAssertEqual(indoorPanel.canvas.route.last,TravelDestination.city[shopIndex].point)
    let pinButton = try XCTUnwrap(controls.compactMap { $0 as? NSButton }.first { $0.title == "Set destination" })
    pinButton.performClick(nil)
    XCTAssertEqual(pin?.destination.id,"city.north-iron-market")
    indoorPanel.layoutSubtreeIfNeeded()
    let indoorBitmap = try XCTUnwrap(indoorPanel.bitmapImageRepForCachingDisplay(in:indoorPanel.bounds))
    indoorPanel.cacheDisplay(in:indoorPanel.bounds,to:indoorBitmap)
    XCTAssertGreaterThan(indoorBitmap.pixelsWide,600)
    if let directory {
      try XCTUnwrap(indoorBitmap.representation(using:.png,properties:[:])).write(to:directory.appendingPathComponent("home-to-market.png"))
    }

    let nair = try XCTUnwrap(RegionalHomes.homes.first { $0.id == "regional.sangam.courtyard-07" })
    indoor.scene.player.position = nair.aisle
    let regional = TravelMapPanel(session:indoor,guidance:nil,footways:nil,onClose:{},onPin:{pin = $0})
    window.contentView = regional
    let regionalControls = children(regional)
    let destinations = try XCTUnwrap(regionalControls.compactMap { $0 as? NSPopUpButton }.first)
    let provisions = try XCTUnwrap(TravelDestination.region.firstIndex { $0.id == RegionalShops.sangam.id })
    destinations.selectItem(at:provisions)
    _ = destinations.sendAction(destinations.action,to:destinations.target)
    let route = regional.canvas.route
    XCTAssertEqual(route.first,nair.aisle)
    XCTAssertEqual(route.last,RegionalShops.sangam.outside)
    let overview = try XCTUnwrap(regionalControls.compactMap { $0 as? NSButton }.first { $0.title == "Show region" })
    XCTAssertFalse(overview.isHidden)
    overview.performClick(nil)
    XCTAssertTrue(regional.canvas.regionalOverview)
    overview.performClick(nil)
    XCTAssertFalse(regional.canvas.regionalOverview)
    XCTAssertEqual(regional.canvas.route,route)
    regional.layoutSubtreeIfNeeded()
    if let directory {
      let rep = try XCTUnwrap(regional.bitmapImageRepForCachingDisplay(in:regional.bounds))
      regional.cacheDisplay(in:regional.bounds,to:rep)
      try XCTUnwrap(rep.representation(using:.png,properties:[:])).write(to:directory.appendingPathComponent("sangam-walk.png"))
    }
    let setRegional = try XCTUnwrap(regionalControls.compactMap { $0 as? NSButton }.first { $0.title == "Set destination" })
    setRegional.performClick(nil)
    XCTAssertEqual(pin?.path,route)
    XCTAssertEqual(pin?.destination.id,RegionalShops.sangam.id)

    let far = try XCTUnwrap(TravelDestination.region.firstIndex { $0.id.hasPrefix("regional.foothill") })
    destinations.selectItem(at:far)
    _ = destinations.sendAction(destinations.action,to:destinations.target)
    XCTAssertTrue(regional.canvas.route.isEmpty)
    XCTAssertTrue(overview.isHidden)
    var driver = indoor
    driver.scene.driving = true
    driver.scene.car.position = RegionalShops.sangam.approachPath[0]
    let dashboard = TravelMapPanel(session:driver,guidance:nil,footways:nil,onClose:{},onPin:{_ in})
    let driverPicker = try XCTUnwrap(children(dashboard).compactMap { $0 as? NSPopUpButton }.first)
    driverPicker.selectItem(at:provisions)
    _ = driverPicker.sendAction(driverPicker.action,to:driverPicker.target)
    XCTAssertTrue(dashboard.canvas.route.isEmpty)

    closed = false
    let escape = try XCTUnwrap(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],
      timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"\u{1b}",
      charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53))
    XCTAssertTrue(panel.performKeyEquivalent(with:escape))
    XCTAssertTrue(closed)
  }
}
