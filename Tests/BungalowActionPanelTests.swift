import AppKit
import MetalKit
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class BungalowActionPanelTests: XCTestCase {
  @MainActor
  func testKeyboardOperatesNativePanelAndRevalidatesWardrobe() throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:660,height:418),
                          styleMask:[.titled],backing:.buffered,defer:false)
    let panel = BungalowActionPanel()
    window.contentView = NSView(frame:window.contentRect(forFrameRect:window.frame))
    window.contentView!.addSubview(panel)
    panel.frame = NSRect(x:338,y:62,width:310,height:304)
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    BungalowQA.face(.wardrobe,from:KavyaBungalow.wardrobeApproach,in:&session)
    let expressions = Set(BungalowAppearance.Expression.allCases)
    let refresh = {
      panel.refresh(session.hudRows(panel.tab,wardrobe:true,expressions:expressions),caption:"Choose an action.")
    }
    panel.tabChanged = refresh
    var chosen: BungalowHUDChoice?
    panel.select = { choice in
      chosen = choice
      _ = session.activateHUD(choice,tab:panel.tab,wardrobe:true,expressions:expressions)
      refresh()
    }
    var closed = false
    panel.close = { closed = true }
    func key(_ code:UInt16,_ char:String) throws -> NSEvent {
      try XCTUnwrap(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
        windowNumber:window.windowNumber,context:nil,characters:char,charactersIgnoringModifiers:char,
        isARepeat:false,keyCode:code))
    }
    refresh()
    panel.layoutSubtreeIfNeeded()
    panel.focusList()
    XCTAssertTrue(window.firstResponder is NSTableView)
    XCTAssertTrue(panel.performKeyEquivalent(with:try key(19,"2")))
    XCTAssertEqual(panel.tab,.wardrobe)
    let table = try XCTUnwrap(window.firstResponder as? NSTableView)
    XCTAssertEqual(table.numberOfRows,18)
    XCTAssertGreaterThan(table.visibleRect.height,44)
    XCTAssertLessThan(table.visibleRect.height,table.frame.height)
    table.keyDown(with:try key(36,"\r"))
    XCTAssertEqual(chosen,.toggle(.innerTop))
    XCTAssertFalse(session.homeAppearance.isVisible(.innerTop))
    table.keyDown(with:try key(49," "))
    XCTAssertTrue(session.homeAppearance.isVisible(.innerTop))
    table.selectRowIndexes(IndexSet(integer:2),byExtendingSelection:false)
    session.scene.player.position = KavyaBungalow.start
    table.keyDown(with:try key(36,"\r"))
    XCTAssertEqual(session.homeAppearance.selectedItem(for:.innerTop).id,"inner-top-cotton")
    table.keyDown(with:try key(20,"3"))
    XCTAssertEqual(panel.tab,.face)
    table.selectRowIndexes(IndexSet(integer:1),byExtendingSelection:false)
    table.keyDown(with:try key(36,"\r"))
    XCTAssertEqual(session.homeAppearance.expression,.smile)
    table.keyDown(with:try key(4,"h"))
    XCTAssertTrue(closed)
  }
}
