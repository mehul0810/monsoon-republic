import AegisCore
import AegisMetal
import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowDoorTests: XCTestCase {
  private func pressE(_ session: inout QuarterSession) {
    session.input.key(14, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    session.input.key(14, pressed: false)
  }
  private func tick(_ session: inout QuarterSession, _ count: Int) {
    for _ in 0..<count { session.advance(StreetSimulation.fixedStep) }
  }
  func testEachRoomDoorCanCloseAndOpenIndependently() {
    for room in BungalowDoors.Room.allCases {
      var s = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
      s.scene.player.position = room.threshold + [room.swing < 0 ? 1.2 : -1.2, 0]
      s.yaw = room.swing < 0 ? -.pi / 2 : .pi / 2
      XCTAssertEqual(s.interaction.prompt, "E · Close \(room.name) door")
      pressE(&s); tick(&s, 45)
      XCTAssertEqual(s.bungalowDoors.progress(room), 0, accuracy: 0.001, "\(room.name)")
      XCTAssertEqual(s.interaction.prompt, "E · Open \(room.name) door")
      XCTAssertTrue(BungalowDoors.bounds(room, progress: s.bungalowDoors.progress(room)).contains { $0.contains(room.threshold) })
      for other in BungalowDoors.Room.allCases where other != room {
        XCTAssertEqual(s.bungalowDoors.progress(other), 1, accuracy: 0.001)
      }
      pressE(&s); tick(&s, 45)
      XCTAssertEqual(s.bungalowDoors.progress(room), 1, accuracy: 0.001)
      XCTAssertFalse(BungalowDoors.bounds(room, progress: s.bungalowDoors.progress(room)).contains { $0.contains(room.threshold) })
    }
  }

  func testBedroomHasPrivateRouteToEnSuiteAndBathroomDoorBlocksIt() {
    let bedroom = SIMD2<Float>(47.7, 6.35)
    let bathroom = SIMD2<Float>(52.4, 6.35)
    let distance = simd_distance(bedroom, bathroom)
    let open = KavyaBungalow.walls + BungalowDoors().blockers
    XCTAssertEqual(FollowCamera.clearDistance(from: bedroom, toward: bathroom,
      blockers: open, padding: 0.13), distance, accuracy: 0.01)

    let closed = KavyaBungalow.walls + BungalowDoors.Room.allCases.flatMap { room in
      BungalowDoors.bounds(room, progress: room == .bathroom ? 0 : 1)
    }
    XCTAssertLessThan(FollowCamera.clearDistance(from: bedroom, toward: bathroom,
      blockers: closed, padding: 0.13), distance)
    // The public can reach the garden around the west side without crossing
    // the bedroom or the suite, even when its privacy door is closed.
    let yardStart = SIMD2<Float>(42.9, -2)
    let sidePath = SIMD2<Float>(40, -2)
    XCTAssertEqual(FollowCamera.clearDistance(from: yardStart, toward: sidePath,
      blockers: closed + KavyaBungalow.furniture, padding: 0.13),
      simd_distance(yardStart, sidePath), accuracy: 0.01)
    XCTAssertEqual(FollowCamera.clearDistance(from: sidePath, toward: [40, 9],
      blockers: closed + KavyaBungalow.furniture, padding: 0.13), 11, accuracy: 0.01)
    // A partition prevents a shortcut into the vestibule from the public hall.
    XCTAssertLessThan(FollowCamera.clearDistance(from: [50, 3.8], toward: [50, 5.0],
      blockers: KavyaBungalow.walls, padding: 0.13), 1.2)

    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = bedroom
    session.yaw = .pi / 2
    session.input.key(13, pressed: true)
    // Test crossing the threshold independently of the authored gait speed.
    for _ in 0..<360 {
      if session.scene.player.position.x > 51.6 { break }
      session.advance(StreetSimulation.fixedStep)
    }
    session.input.key(13, pressed: false)
    XCTAssertGreaterThan(session.scene.player.position.x, 51.6)
    XCTAssertLessThan(abs(session.scene.player.position.y - bedroom.y), 0.2)
  }

  func testClosedLeafBlocksWalkingAndOpeningRestoresPassage() {
    let room = BungalowDoors.Room.living
    var s = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    s.scene.player.position = [50,-4.4]; s.yaw = -.pi / 2
    pressE(&s); tick(&s, 45)
    XCTAssertEqual(s.bungalowDoors.progress(room), 0, accuracy: 0.001)
    s.input.key(13, pressed: true); tick(&s, 180); s.input.key(13, pressed: false); tick(&s, 20)
    XCTAssertGreaterThanOrEqual(s.scene.player.position.x, room.hinge.x + 0.34)
    XCTAssertLessThan(s.scene.player.position.x, 49.3)
    pressE(&s); tick(&s, 45)
    XCTAssertEqual(s.bungalowDoors.progress(room), 1, accuracy: 0.001)
    s.input.key(13, pressed: true); tick(&s, 160); s.input.key(13, pressed: false)
    XCTAssertLessThan(s.scene.player.position.x, 47.8)
  }

  func testDoorStopsBeforeSweepingIntoPlayerAndRetries() {
    let room = BungalowDoors.Room.living
    var s = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    s.scene.player.position = room.threshold; s.yaw = -.pi / 2
    pressE(&s); tick(&s, 45)
    XCTAssertGreaterThan(s.bungalowDoors.progress(room), 0.1)
    XCTAssertLessThan(s.bungalowDoors.progress(room), 1)
    XCTAssertTrue(s.event.contains("door blocked"))
    XCTAssertFalse(BungalowDoors.bounds(room, progress: s.bungalowDoors.progress(room)).contains { $0.contains(s.scene.player.position, margin: 0.28) })
    // Move into the hall, then the prompt and E must resume closing, not reverse it.
    s.yaw = .pi / 2
    s.input.key(13, pressed: true); tick(&s, 45); s.input.key(13, pressed: false); tick(&s, 15)
    s.yaw = -.pi / 2
    XCTAssertEqual(s.interaction.prompt, "E · Close living room door")
    pressE(&s); tick(&s, 45)
    XCTAssertEqual(s.bungalowDoors.progress(room), 0, accuracy: 0.001)
    XCTAssertEqual(s.interaction.prompt, "E · Open living room door")
    pressE(&s); tick(&s, 45)
    XCTAssertEqual(s.bungalowDoors.progress(room), 1, accuracy: 0.001)
  }

  func testMovingDoorReversesFromItsCurrentPartialAngle() {
    var doors = BungalowDoors()
    let room = BungalowDoors.Room.kitchen
    let clear = SIMD2<Float>(50,-4.4)
    doors.toggle(room)
    for _ in 0..<10 { _ = doors.advance(1 / 60, player: clear) }
    let partial = doors.progress(room)
    XCTAssertGreaterThan(partial, 0)
    XCTAssertLessThan(partial, 1)
    XCTAssertTrue(doors.nextActionOpens(room))
    doors.toggle(room)
    for _ in 0..<20 { _ = doors.advance(1 / 60, player: clear) }
    XCTAssertEqual(doors.progress(room), 1, accuracy: 0.001)
  }

  func testBlockedOpeningRetriesThePendingDirection() {
    var doors = BungalowDoors()
    let room = BungalowDoors.Room.living
    doors.toggle(room)
    for _ in 0..<45 { _ = doors.advance(1 / 60, player: [50,-4.4]) }
    XCTAssertEqual(doors.progress(room), 0, accuracy: 0.001)
    doors.toggle(room)
    var blocked = false
    for _ in 0..<45 {
      if doors.advance(1 / 60, player: [48.2,-5.25]) == room { blocked = true; break }
    }
    XCTAssertTrue(blocked)
    XCTAssertGreaterThan(doors.progress(room), 0)
    XCTAssertLessThan(doors.progress(room), 1)
    XCTAssertTrue(doors.nextActionOpens(room))
    doors.toggle(room)
    for _ in 0..<45 { _ = doors.advance(1 / 60, player: [50,-4.4]) }
    XCTAssertEqual(doors.progress(room), 1, accuracy: 0.001)
  }

  func testFacingSelectsCorrectDoorAndResetRestoresAllOpen() {
    var s = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    s.scene.player.position = [50,-4.4]
    s.yaw = -.pi / 2
    XCTAssertEqual(s.interaction.prompt, "E · Close living room door")
    pressE(&s); tick(&s, 45)
    s.yaw = .pi / 2
    XCTAssertEqual(s.interaction.prompt, "E · Close kitchen door")
    pressE(&s); tick(&s, 45)
    XCTAssertEqual(s.bungalowDoors.progress(.living), 0, accuracy: 0.001)
    XCTAssertEqual(s.bungalowDoors.progress(.kitchen), 0, accuracy: 0.001)
    s.input.key(15, pressed: true); s.advance(StreetSimulation.fixedStep)
    for room in BungalowDoors.Room.allCases { XCTAssertEqual(s.bungalowDoors.progress(room), 1, accuracy: 0.001) }
    XCTAssertEqual(s.scene.player.position, KavyaBungalow.start)
  }

  func testRenderedLeafChangesWithDoorState() throws {
    guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal unavailable") }
    let layout = KavyaBungalow.layout
    let renderer = try QuarterPlayRenderer(layout: layout, art: DistrictDecoration.roomAwning(),
      appearance: QuarterAppearance(), occluders: .empty)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
      width: 640, height: 400, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = .shared
    let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
    var open = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: false)
    open.scene.player.position = [50,0]
    var closed = open
    var doors = BungalowDoors()
    doors.toggle(.living)
    for _ in 0..<45 { _ = doors.advance(1 / 60, player: [50,-4.4]) }
    XCTAssertEqual(doors.progress(.living), 0, accuracy: 0.001)
    closed.bungalowDoors = doors
    let view = QuarterViewpoint(eye: [50.15,1.72,-4.4], target: [48.8,1.2,-4.4])
    func render(_ state: QuarterSession) throws -> [UInt32] {
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(state, into: target, command: command, observation: view)
      command.commit(); command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed, command.error?.localizedDescription ?? "incomplete Metal command")
      var pixels = [UInt32](repeating: 0, count: 640 * 400)
      pixels.withUnsafeMutableBytes {
        target.getBytes($0.baseAddress!, bytesPerRow: 640 * 4,
                        from: MTLRegionMake2D(0,0,640,400), mipmapLevel: 0)
      }
      return pixels
    }
    let openPixels = try render(open), closedPixels = try render(closed)
    XCTAssertGreaterThan(zip(openPixels,closedPixels).lazy.filter { $0 != $1 }.count, 1000)
    if let output = ProcessInfo.processInfo.environment["MONSOON_DOOR_CAPTURE"], !output.isEmpty {
      let export = try SmokeFrameExport(path: output)
      try export.write(openPixels, width: 640, height: 400, name: "door-open.png")
      try export.write(closedPixels, width: 640, height: 400, name: "door-closed.png")
    }
  }


  func testDiagonalLeafLeavesNearbySpaceClearAndProtectsCamera() {
    let room = BungalowDoors.Room.living
    let segments = BungalowDoors.bounds(room, progress: 0.5)
    let direction = SIMD2<Float>(-sqrt(0.5), sqrt(0.5))
    let onLeaf = room.hinge + direction * 1.2
    // This is inside the old single AABB but well clear of the diagonal leaf.
    let clearSpace = room.hinge + [-1.15, 0.20]
    XCTAssertFalse(segments.contains { $0.contains(clearSpace, margin: 0.28) })
    XCTAssertTrue(segments.contains { $0.contains(onLeaf, margin: 0.28) })
    let cameraStart = onLeaf + [0.7, 0]
    let cameraEnd = onLeaf - [0.7, 0]
    XCTAssertLessThan(FollowCamera.clearDistance(from: cameraStart, toward: cameraEnd,
      blockers: segments, padding: 0.13), 1.4)
  }

  func testBlockedSwingStopsBeforeDiagonalLeafReachesPlayer() {
    var doors = BungalowDoors()
    let room = BungalowDoors.Room.living
    doors.toggle(room)
    let player = room.hinge + [-0.9, 0.9]
    var blocked = false
    for _ in 0..<45 {
      if doors.advance(1 / 60, player: player) == room { blocked = true; break }
    }
    XCTAssertTrue(blocked)
    XCTAssertGreaterThan(doors.progress(room), 0)
    XCTAssertLessThan(doors.progress(room), 1)
    XCTAssertFalse(BungalowDoors.bounds(room, progress: doors.progress(room)).contains {
      $0.contains(player, margin: 0.28)
    })
  }

  func testEntireSwingStaysClearOfFurnitureAndCameraUsesLeafBounds() {
    func overlaps(_ a: Bounds, _ b: Bounds) -> Bool {
      a.lower.x < b.upper.x && a.upper.x > b.lower.x && a.lower.y < b.upper.y && a.upper.y > b.lower.y
    }
    for room in BungalowDoors.Room.allCases {
      for step in 0...20 {
        let leaf = BungalowDoors.bounds(room, progress: Float(step) / 20)
        XCTAssertFalse(leaf.contains { segment in KavyaBungalow.furniture.contains { overlaps(segment, $0) } }, "\(room.name) leaf crosses furniture")
      }
    }
    let door = BungalowDoors.bounds(.living, progress: 0)
    let clear = FollowCamera.clearDistance(from: [50,-4.4], toward: [47,-4.4], blockers: door, padding: 0.13)
    XCTAssertLessThan(clear, 3)
  }
}
