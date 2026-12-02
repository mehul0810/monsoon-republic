import AegisCore
import AegisMetal
import Metal
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class BungalowTests: XCTestCase {
  func testHomeContainsRequestedRoomsAndWalkablePlot() {
    let layout = KavyaBungalow.layout
    XCTAssertTrue(layout.footprint.contains(layout.playerStart, margin: -0.28))
    XCTAssertEqual(KavyaBungalow.place(at:[45,-4]), "Living room")
    XCTAssertEqual(KavyaBungalow.place(at:[55,-4]), "Kitchen")
    XCTAssertEqual(KavyaBungalow.place(at:[45,4]), "Bedroom")
    XCTAssertEqual(KavyaBungalow.place(at:[55,4]), "Bathroom")
    XCTAssertEqual(KavyaBungalow.place(at:[50,-14]), "Front garden")
    XCTAssertEqual(KavyaBungalow.place(at:[50,12]), "Backyard")
    XCTAssertEqual(KavyaBungalow.bed.upper.x - KavyaBungalow.bed.lower.x, 2.05, accuracy: 0.001)
    XCTAssertGreaterThan(KavyaBungalow.bed.upper.y - KavyaBungalow.bed.lower.y, 2)
    XCTAssertTrue(layout.buildings.contains(KavyaBungalow.wardrobe))
    XCTAssertTrue(layout.buildings.contains(KavyaBungalow.wardrobeExtension))
    XCTAssertTrue(layout.buildings.contains(KavyaBungalow.toilet))
    XCTAssertTrue(layout.buildings.contains(KavyaBungalow.washbasin))
    XCTAssertEqual(KavyaBungalow.verandaRoof.lower, SIMD2<Float>(44.25,-10.15))
    XCTAssertEqual(KavyaBungalow.verandaRoof.upper, SIMD2<Float>(55.75,-7.95))
    XCTAssertEqual(KavyaBungalow.verandaRoofTop, 2.84, accuracy:0.0001)
    XCTAssertTrue(KavyaBungalow.verandaRoof.contains([50,-9.2]))
    XCTAssertFalse(KavyaBungalow.verandaRoof.contains([50,-10.4]))
    XCTAssertTrue(KavyaBungalow.poolEdge.allSatisfy { layout.buildings.contains($0) })
  }

  func testPlayerCanWalkBetweenRoomsAndBothOutdoorAreas() throws {
    var session = QuarterSession(KavyaBungalow.layout, phoneAvailable: false, experimentalPhysics: false)
    func walk(_ target: SIMD2<Float>, file: StaticString = #filePath, line: UInt = #line) {
      session.input.key(13, pressed:true)
      for _ in 0..<1600 {
        let delta = target - session.scene.player.position
        if simd_length(delta) < 0.20 { break }
        session.yaw = atan2(delta.x,-delta.y)
        session.advance(StreetSimulation.fixedStep)
      }
      session.input.key(13, pressed:false)
      for _ in 0..<15 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertLessThan(simd_distance(session.scene.player.position,target),0.30,
                        "walk blocked near \(session.scene.player.position) toward \(target)", file:file,line:line)
    }
    walk([50,-5])
    walk([46,-4.4])
    walk([50,-4.4])
    walk([53,-4.4])
    walk([50,-4.4])
    walk([50,3])
    walk([46.65,3])
    walk([46.65,4.55])
    walk(KavyaBungalow.wardrobeApproach)
    // Walk from the bedroom through its private vestibule into the en-suite.
    walk([47,4.8])
    walk([47.7,6.35])
    walk([52.4,6.35])
    walk([54,5.8])
    // The suite's rear doorway opens directly onto the backyard.
    walk([52.4,6.35])
    walk([50,6.35])
    walk([50,10])
    walk([50,6.35])
    walk([47.7,6.35])
    walk([47,3])
    walk([50,3])
    // The living-room garden door also leads around the west side of the
    // house, so the backyard remains accessible when the suite is private.
    walk([50,-4.4])
    walk([46,-4.4])
    walk([42.9,-2])
    walk([40,-2])
    walk([40,9])
    walk([50,10])
    session.input.key(15, pressed:true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(session.scene.player.position,KavyaBungalow.start)
  }

  func testWallAndPoolEdgesPreventWalkingThrough() {
    func check(from: SIMD2<Float>, heading: Float, isBlocked: (SIMD2<Float>) -> Bool) {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
      session.scene.player.position = from
      session.yaw = heading
      session.input.key(13, pressed:true)
      for _ in 0..<400 { session.advance(StreetSimulation.fixedStep) }
      XCTAssertTrue(isBlocked(session.scene.player.position), "unexpected position: \(session.scene.player.position)")
    }
    check(from:[45,-11], heading:.pi) { $0.y < -8.25 }
    check(from:[55,9], heading:.pi) { $0.y < 10.65 }
  }

  func testInteractionDoesNotReferToHiddenCar() {
    for location: SIMD2<Float> in [KavyaBungalow.start, [46,-4.4], [50,10]] {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
      session.scene.player.position = location
      XCTAssertNil(session.interaction.prompt)
      session.input.key(14, pressed:true)
      session.advance(StreetSimulation.fixedStep)
      XCTAssertFalse(session.scene.driving)
      XCTAssertNil(session.transfer)
      XCTAssertEqual(session.eventTime, 0)
      XCTAssertTrue(session.event.isEmpty)
    }
  }

  func testColumnsAndTelevisionConsoleBlockMovement() {
    func walkInto(_ start: SIMD2<Float>, heading: Float) -> SIMD2<Float> {
      var session = QuarterSession(KavyaBungalow.layout, phoneAvailable:false, experimentalPhysics:false)
      session.scene.player.position = start
      session.yaw = heading
      session.input.key(13, pressed:true)
      for _ in 0..<180 { session.advance(StreetSimulation.fixedStep) }
      return session.scene.player.position
    }
    for column in KavyaBungalow.verandaColumns {
      let x = (column.lower.x + column.upper.x)/2
      let position = walkInto([x,-11.5], heading:.pi)
      XCTAssertLessThanOrEqual(position.y, column.lower.y - 0.27)
      XCTAssertGreaterThan(position.y, column.lower.y - 0.34)
    }
    let planter = KavyaBungalow.planters[0]
    let planterX = (planter.lower.x + planter.upper.x) / 2
    let atPlanter = walkInto([planterX,-15.5], heading:.pi)
    XCTAssertLessThanOrEqual(atPlanter.y, planter.lower.y - 0.27)
    XCTAssertGreaterThan(atPlanter.y, planter.lower.y - 0.34)
    let upper = KavyaBungalow.kitchenWallCabinet
    let atCabinet = walkInto([57,-3.0], heading:.pi/2)
    XCTAssertLessThanOrEqual(atCabinet.x, upper.lower.x - 0.27)
    XCTAssertGreaterThan(atCabinet.x, upper.lower.x - 0.34)
    let console = KavyaBungalow.televisionConsole
    let fromSouth = walkInto([47.9,-2.5], heading:.pi)
    XCTAssertLessThanOrEqual(fromSouth.y, console.lower.y - 0.27)
    XCTAssertGreaterThan(fromSouth.y, console.lower.y - 0.34)
    let fromWest = walkInto([46,-1], heading:.pi/2)
    XCTAssertLessThanOrEqual(fromWest.x, console.lower.x - 0.27)
    XCTAssertGreaterThan(fromWest.x, console.lower.x - 0.34)
  }

  func testWardrobeCacheKeepsSubmittedFramesAndResets() throws {
    guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal unavailable") }
    let layout = KavyaBungalow.layout
    let renderer = try QuarterPlayRenderer(layout: layout, art: DistrictDecoration.roomAwning(),
      appearance: QuarterAppearance(), occluders: .empty)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
      width: 320, height: 200, mipmapped: false)
    descriptor.usage = .renderTarget
    descriptor.storageMode = .shared
    let gate = try XCTUnwrap(renderer.device.makeSharedEvent())
    defer { gate.signaledValue = 1 }
    var targets: [any MTLTexture] = []
    var session = QuarterSession(layout, phoneAvailable: false, experimentalPhysics: false)
    session.scene.player.position = KavyaBungalow.wardrobeApproach
    let initial = try XCTUnwrap(session.wardrobeDisplay).renderKey
    let initialSession = session
    var commands: [any MTLCommandBuffer] = []
    func submit() throws {
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
      if commands.isEmpty { command.encodeWaitForEvent(gate, value: 1) }
      try renderer.encode(session, into: target, command: command)
      command.commit()
      commands.append(command)
      targets.append(target)
    }
    try submit()
    XCTAssertEqual(renderer.wardrobeUploadCount, 1)
    try submit()
    XCTAssertEqual(renderer.wardrobeUploadCount, 1, "unchanged fabric reuses the buffer")
    for _ in 0..<120 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertNotEqual(session.wardrobeDisplay?.renderKey, initial)
    let changedSession = session
    try submit()
    XCTAssertEqual(renderer.wardrobeUploadCount, 2)
    session.input.key(15, pressed: true)
    session.advance(StreetSimulation.fixedStep)
    XCTAssertNotEqual(session.wardrobeDisplay?.renderKey, initial)
    session.scene.player.position = KavyaBungalow.wardrobeApproach
    try submit()
    XCTAssertEqual(renderer.wardrobeUploadCount, 3, "reset uploads a new resting state")
    // The first command is held until every later frame has been encoded, so
    // replacing a cache buffer happens while the previous frame is in flight.
    XCTAssertNotEqual(commands[0].status, .completed)
    gate.signaledValue = 1
    for command in commands {
      command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed, command.error?.localizedDescription ?? "Metal command incomplete")
    }
    func pixels(_ texture: any MTLTexture) -> [UInt32] {
      var values = [UInt32](repeating: 0, count: 320 * 200)
      values.withUnsafeMutableBytes {
        texture.getBytes($0.baseAddress!, bytesPerRow: 320 * 4,
                         from: MTLRegionMake2D(0, 0, 320, 200), mipmapLevel: 0)
      }
      return values
    }
    let referenceRenderer = try QuarterPlayRenderer(layout: layout, art: DistrictDecoration.roomAwning(),
      appearance: QuarterAppearance(), occluders: .empty)
    let reference = try XCTUnwrap(referenceRenderer.device.makeTexture(descriptor: descriptor))
    let referenceCommand = try XCTUnwrap(referenceRenderer.queue.makeCommandBuffer())
    try referenceRenderer.encode(changedSession, into: reference, command: referenceCommand)
    referenceCommand.commit()
    referenceCommand.waitUntilCompleted()
    XCTAssertEqual(referenceCommand.status, .completed)
    let restReference = try XCTUnwrap(referenceRenderer.device.makeTexture(descriptor:descriptor))
    let restReferenceCommand = try XCTUnwrap(referenceRenderer.queue.makeCommandBuffer())
    try referenceRenderer.encode(initialSession, into:restReference, command:restReferenceCommand)
    restReferenceCommand.commit()
    restReferenceCommand.waitUntilCompleted()
    XCTAssertEqual(restReferenceCommand.status,.completed)
    func mismatch(_ a: [UInt32], _ b: [UInt32]) -> Int {
      zip(a,b).reduce(into:0) { count, pair in if pair.0 != pair.1 { count += 1 } }
    }
    let resting = pixels(targets[0])
    let unchanged = pixels(targets[1])
    let independentRest = pixels(restReference)
    XCTAssertEqual(mismatch(resting,unchanged),0,"unchanged frames retain the same output")
    XCTAssertEqual(mismatch(resting,independentRest),0,"first queued resting frame matches an independent render")
    XCTAssertEqual(mismatch(unchanged,independentRest),0,"second queued resting frame matches an independent render")
    XCTAssertTrue(resting != pixels(targets[2]), "simulation must visibly change the fixed view")
    XCTAssertEqual(mismatch(resting,pixels(targets[3])),0,"reset at the same view restores the resting output")
    XCTAssertTrue(pixels(targets[2]) == pixels(reference), "queued changed frame matches an independent render")
  }

  func testSceneGeometryIsBounded() {
    let scene = QuarterStreetscape.bungalow()
    XCTAssertFalse(scene.batches.isEmpty)
    // Focus mode does not load the regional terrain or Sangam material maps.
    XCTAssertNil(scene.batches[.regionalGround])
    XCTAssertNil(scene.batches[.sangamTerrazzo])
    let all = scene.batches.values.flatMap { $0 }
    XCTAssertGreaterThan(all.count, 1000)
    XCTAssertLessThan(all.count, 100_000)
    XCTAssertTrue(all.allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite })
  }
}
