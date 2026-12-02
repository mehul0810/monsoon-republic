import AegisCore
import Metal
import MonsoonAssets
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowNeighborsTests: XCTestCase {
  func testNeighborsWalkIndependentlyAndStopForConversation() throws {
    var neighbors = BungalowNeighbors()
    XCTAssertEqual(neighbors.people.count,3)
    XCTAssertEqual(Set(neighbors.people.map(\.name)).count,3)
    let starts = neighbors.people.map(\.position)
    for _ in 0..<30 { neighbors.advance(0.1,player:[35,-10],blockers:[]) }
    XCTAssertTrue(zip(starts,neighbors.people).allSatisfy { simd_distance($0,$1.position) > 0.5 })
    let first = neighbors.people[0].position
    XCTAssertNotNil(neighbors.talk(0,player:first+[0,1]))
    for _ in 0..<20 { neighbors.advance(0.1,player:[35,-10],blockers:[]) }
    XCTAssertLessThan(simd_distance(first,neighbors.people[0].position),0.01)
    XCTAssertEqual(neighbors.people[0].expression,.pleased)
    XCTAssertEqual(neighbors.playerExpression,.smile)
  }

  func testNativeKeysRequireBondAndInvitationVisitsHouse() throws {
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    var keys = BungalowKeyControls(clips:[],layers:[],expressions:[])
    func standNearNeighbor(_ session: inout QuarterSession) {
      let person = session.bungalowNeighbors.people[0]
      session.scene.player.position = person.position + [0,-0.9]
      session.yaw = .pi
      session.facing = .pi
    }
    standNearNeighbor(&session)
    XCTAssertFalse(session.inviteBungalowNeighbor(0))
    for turn in 1...3 {
      standNearNeighbor(&session)
      guard case .bungalowNeighbor(let index,_,_) = session.interaction else { return XCTFail("Neighbor not reachable") }
      XCTAssertEqual(index,0)
      XCTAssertTrue(keys.press(14,in:&session))
      session.advance(StreetSimulation.fixedStep)
      XCTAssertEqual(session.bungalowNeighbors.people[0].bond,turn)
      if turn < 3 {
        for _ in 0..<250 { session.advance(StreetSimulation.fixedStep) }
      }
    }
    standNearNeighbor(&session)
    XCTAssertTrue(keys.prompts(in:session).contains { $0.key == BungalowKeyControls.inviteKey })
    XCTAssertTrue(keys.press(BungalowKeyControls.inviteKey,in:&session))
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit,.waiting)
    session.scene.player.position = [38,-12]
    for _ in 0..<5000 where session.bungalowNeighbors.people[0].visit != .visiting {
      session.advance(StreetSimulation.fixedStep)
    }
    let guest = session.bungalowNeighbors.people[0]
    XCTAssertEqual(guest.visit,.visiting,"Guest stopped at \(guest.position)")
    XCTAssertTrue(KavyaBungalow.house.contains(guest.position))
  }

  func testThreeGuestsQueueVisitAndReturn() {
    var social = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for index in 0..<3 {
      for _ in 0..<3 {
        XCTAssertNotNil(social.talk(index,player:[35,-10]))
        for _ in 0..<41 { social.advance(0.1,player:[35,-10],blockers:blockers) }
      }
    }
    for index in 0..<3 { XCTAssertNotNil(social.invite(index)) }
    var visited = Set<Int>()
    for _ in 0..<3600 {
      social.advance(0.1,player:[35,-10],blockers:blockers)
      for index in 0..<3 where social.people[index].visit == .visiting { visited.insert(index) }
      if visited.count == 3 && social.people.allSatisfy({ $0.visit == .walking }) { break }
    }
    XCTAssertEqual(visited,Set(0..<3))
    XCTAssertTrue(social.people.allSatisfy { $0.visit == .walking },"Guests: \(social.people.map { ($0.visit,$0.position) })")
  }

  func testNeighborExpressesConcernAtReachableCloseDistance() {
    var social = BungalowNeighbors()
    let nearby = social.people[0].position + SIMD2<Float>(0,0.8)
    social.advance(0.1,player:nearby,blockers:[])
    XCTAssertEqual(social.people[0].expression,.concerned)
  }

  func testWallsBlockConversationAndInvitation() {
    let social = BungalowNeighbors()
    let player = SIMD2<Float>(42,-16.35)
    let wall = Bounds([41,-17.15],[43,-16.95])
    XCTAssertNotNil(social.candidate(player:player,yaw:0,blockers:[]))
    XCTAssertNil(social.candidate(player:player,yaw:0,blockers:[wall]))
    XCTAssertFalse(social.canInvite(0))
  }

  func testNeighborReactionChangesRenderedFace() throws {
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil,"Requires a Metal GPU")
    let layout = KavyaBungalow.layout
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.roomAwning(),
                                           appearance:QuarterAppearance(),occluders:.empty)
    var neutral = QuarterSession(layout,phoneAvailable:false,experimentalPhysics:false)
    let npc = neutral.bungalowNeighbors.people[0]
    neutral.scene.player.position = npc.position + [1,0]
    var talking = neutral
    XCTAssertNotNil(talking.bungalowNeighbors.talk(0,player:talking.scene.player.position))
    let view = QuarterViewpoint(eye:[npc.position.x+0.70,1.62,npc.position.y],
                                target:[npc.position.x,1.58,npc.position.y])
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,width:320,height:180,mipmapped:false)
    descriptor.storageMode = .shared
    descriptor.usage = .renderTarget
    func pixels(_ session: QuarterSession) throws -> [UInt32] {
      let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:descriptor))
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(session,into:target,command:command,observation:view)
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      var pixels = [UInt32](repeating:0,count:320*180)
      pixels.withUnsafeMutableBytes {
        target.getBytes($0.baseAddress!,bytesPerRow:320*4,from:MTLRegionMake2D(0,0,320,180),mipmapLevel:0)
      }
      return pixels
    }
    let before = try pixels(neutral), after = try pixels(talking)
    XCTAssertGreaterThan(zip(before,after).filter { $0 != $1 }.count,10)
  }
}
