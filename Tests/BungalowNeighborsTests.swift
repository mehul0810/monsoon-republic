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

  func testReceivingHandUsesSameBoundedLocalPoseAndWorldTransform() {
    for neighbor in BungalowNeighbors().people {
      var extended = neighbor
      let relaxed = BungalowNeighborMotion.localHand(extended)
      extended.handReach = 1
      let raised = BungalowNeighborMotion.localHand(extended)
      XCTAssertGreaterThan(raised.y,relaxed.y + 0.1)
      XCTAssertGreaterThan(raised.z,relaxed.z + 0.23)
      let result = BungalowNeighborMotion.receivingHand(neighbor:extended)
      let forward = SIMD2<Float>(sin(extended.heading),-cos(extended.heading))
      let horizontal = SIMD2<Float>(result.position.x,result.position.z)-extended.position
      XCTAssertGreaterThan(simd_dot(horizontal,forward),0.3)
      XCTAssertEqual(result.heading,extended.heading)
      XCTAssertEqual(result.position.y,QuarterSession.floor(at:extended.position)+raised.y,accuracy:0.0001)
    }
  }

  func testTeaGestureEasesInAndReturnsAfterRelease() {
    var social = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for _ in 0..<3 {
      XCTAssertNotNil(social.talk(0,player:[35,-10]))
      for _ in 0..<41 { social.advance(0.1,player:[35,-10],blockers:blockers) }
    }
    XCTAssertNotNil(social.invite(0))
    for _ in 0..<1200 where social.people[0].visit != .visiting {
      social.advance(0.1,player:[38,-12],blockers:blockers)
    }
    XCTAssertTrue(social.holdForTea(0,player:[50,-6]))
    XCTAssertEqual(social.people[0].handReach,0)
    social.advance(0.1,player:[38,-12],blockers:blockers)
    XCTAssertGreaterThan(social.people[0].handReach,0)
    XCTAssertLessThan(social.people[0].handReach,1)
    for _ in 0..<6 { social.advance(0.1,player:[38,-12],blockers:blockers) }
    XCTAssertEqual(social.people[0].handReach,1,accuracy:0.001)
    XCTAssertNotNil(social.receiveTea(0,mint:true,player:[50,-6]))
    social.advance(0.1,player:[38,-12],blockers:blockers)
    XCTAssertGreaterThan(social.people[0].cupLook,0)
    for _ in 0..<25 { social.advance(0.1,player:[38,-12],blockers:blockers) }
    XCTAssertEqual(social.people[0].cupLook,0,accuracy:0.001)
    XCTAssertEqual(social.people[0].handReach,1,accuracy:0.001)
    social.releaseTeaGuest(0)
    for _ in 0..<10 { social.advance(0.1,player:[38,-12],blockers:blockers) }
    XCTAssertEqual(social.people[0].handReach,0,accuracy:0.001)
  }

  func testEachReceivingPalmMeetsTheCupAtItsAuthoredHeight() {
    for var guest in BungalowNeighbors().people {
      guest.handReach = 1
      let contact = BungalowNeighborMotion.localHand(guest)
      XCTAssertEqual(contact.y,1.095,accuracy:0.002,guest.name)
      XCTAssertGreaterThan(contact.z,0.27,guest.name)
    }
  }

  func testInvitedGuestCrossesBrisklyAndReturnsToWalkingPace() {
    var social = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for _ in 0..<3 {
      XCTAssertNotNil(social.talk(0,player:[35,-10]))
      for _ in 0..<41 { social.advance(0.1,player:[35,-10],blockers:blockers) }
    }
    XCTAssertNotNil(social.invite(0))
    let base = social.people[0].speed
    var brisk = false, recovered = false
    for _ in 0..<1800 {
      social.advance(0.1,player:[38,-12],blockers:blockers)
      let person = social.people[0]
      XCTAssertLessThanOrEqual(person.gaitSpeed,base*1.8+0.001)
      if person.visit == .crossing && person.gaitSpeed > base*1.15 { brisk = true }
      if brisk && person.visit == .porch && person.speedFactor < 1.05 { recovered = true; break }
    }
    XCTAssertTrue(brisk)
    XCTAssertTrue(recovered)
  }

  func testRainLayerChangesWhileStoppedAndThenWalkingResumes() {
    var social = BungalowNeighbors()
    let start = social.people[0].position
    for _ in 0..<20 { social.advance(0.05,player:[35,-10],blockers:[],rain:0.7) }
    XCTAssertGreaterThan(social.people[0].rainLayer,0)
    XCTAssertLessThan(social.people[0].rainLayer,1)
    XCTAssertEqual(social.people[0].rainAdjust,1)
    XCTAssertGreaterThan(social.people[0].handReach,0)
    XCTAssertEqual(social.people[0].position,start)
    for _ in 0..<60 { social.advance(0.05,player:[35,-10],blockers:[],rain:0.7) }
    XCTAssertEqual(social.people[0].rainLayer,1,accuracy:0.001)
    XCTAssertEqual(social.people[0].rainAdjust,0)
    XCTAssertGreaterThan(simd_distance(social.people[0].position,start),0.5)
    let atRemoval = social.people[0].position
    for _ in 0..<50 { social.advance(0.05,player:[35,-10],blockers:[],rain:0) }
    XCTAssertEqual(social.people[0].rainLayer,0,accuracy:0.001)
    XCTAssertGreaterThan(simd_distance(social.people[0].position,atRemoval),0.01)
  }

  func testHeavyRainProducesBoundedFasterGaitsThenReturnsToWalk() {
    var social = BungalowNeighbors()
    var sawRun = false, sawSprint = false
    for _ in 0..<100 {
      social.advance(0.05,player:[35,-10],blockers:[],rain:1)
      let speed = social.people[0].gaitSpeed
      sawRun = sawRun || speed > 2.2
      sawSprint = sawSprint || speed > 4.0
      XCTAssertLessThanOrEqual(speed,4.2+0.001)
    }
    XCTAssertTrue(sawRun)
    XCTAssertTrue(sawSprint)
    for _ in 0..<100 { social.advance(0.05,player:[35,-10],blockers:[],rain:0) }
    XCTAssertLessThanOrEqual(social.people[0].speedFactor,1.01)
    XCTAssertLessThan(social.people[0].cycle,1)
  }

  func testVisitingGuestReachesSofaSitsRisesAndReturns() {
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for index in 0..<3 {
      var social = BungalowNeighbors()
      for _ in 0..<3 {
        XCTAssertNotNil(social.talk(index,player:[35,-10]))
        for _ in 0..<41 { social.advance(0.1,player:[35,-10],blockers:blockers) }
      }
      XCTAssertNotNil(social.invite(index))
      var seated = false, rose = false, returned = false
      for _ in 0..<1800 {
        social.advance(0.1,player:[38,-12],blockers:blockers)
        let guest = social.people[index]
        if guest.seatAmount > 0.95 {
          seated = true
          XCTAssertLessThan(simd_distance(guest.position,[43.05,-6.10]),0.08)
        }
        if seated && guest.seatAmount < 0.05 { rose = true }
        if rose && guest.visit == .walking { returned = true; break }
      }
      XCTAssertTrue(seated,"Guest \(index) stopped at \(social.people[index].position), phase \(social.people[index].seatPhase)")
      XCTAssertTrue(rose,"Guest \(index) did not rise")
      XCTAssertTrue(returned,"Guest \(index) did not return")
    }
  }

  func testCaptureNeighborSeatAndHandoffForInspection() throws {
    guard let directory = ProcessInfo.processInfo.environment["MONSOON_NPC_CAPTURE"] else { throw XCTSkip("Optional offscreen capture") }
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil,"Requires Metal")
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    var social = BungalowNeighbors()
    for _ in 0..<3 {
      XCTAssertNotNil(social.talk(0,player:[35,-10]))
      for _ in 0..<41 { social.advance(0.1,player:[35,-10],blockers:blockers) }
    }
    XCTAssertNotNil(social.invite(0))
    var sitting: BungalowNeighbors?, seated: BungalowNeighbors?, rising: BungalowNeighbors?
    for _ in 0..<1600 {
      social.advance(0.1,player:[38,-12],blockers:blockers)
      let p = social.people[0]
      if p.seatPhase == .sitting && p.seatAmount > 0.45 && sitting == nil { sitting = social }
      if p.seatPhase == .seated && seated == nil { seated = social }
      if p.seatPhase == .rising && p.seatAmount < 0.55 && rising == nil { rising = social }
      if rising != nil { break }
    }
    let seatedSnapshot = try XCTUnwrap(seated)
    var handoff = seatedSnapshot
    XCTAssertTrue(handoff.holdForTea(0,player:[44,-6.1]))
    XCTAssertNotNil(handoff.receiveTea(0,mint:false,player:[44,-6.1]))
    for _ in 0..<6 { handoff.advance(0.1,player:[44,-6.1],blockers:blockers) }
    var raining = BungalowNeighbors()
    var sprintA: BungalowNeighbors?, sprintB: BungalowNeighbors?
    for _ in 0..<160 {
      raining.advance(0.05,player:[35,-10],blockers:[],rain:1)
      if raining.people[0].gaitSpeed > 4 && sprintA == nil { sprintA = raining }
      else if sprintA != nil && raining.people[0].gaitSpeed > 4 && raining.people[0].cycle > 0.45 { sprintB = raining; break }
    }
    var samples = try [("sitting",XCTUnwrap(sitting)),("seated",seatedSnapshot),("side",seatedSnapshot),
                       ("handoff",handoff),("rising",XCTUnwrap(rising)),
                       ("sprint-a",XCTUnwrap(sprintA)),("sprint-b",XCTUnwrap(sprintB))]
    for index in 0..<3 {
      var actor = BungalowNeighbors()
      for _ in 0..<3 {
        XCTAssertNotNil(actor.talk(index,player:[35,-10]))
        for _ in 0..<41 { actor.advance(0.1,player:[35,-10],blockers:blockers) }
      }
      XCTAssertNotNil(actor.invite(index))
      for _ in 0..<1200 where actor.people[index].visit != .visiting {
        actor.advance(0.1,player:[38,-12],blockers:blockers)
      }
      XCTAssertTrue(actor.holdForTea(index,player:actor.people[index].position+[0,1]))
      XCTAssertNotNil(actor.receiveTea(index,mint:false,player:actor.people[index].position+[0,1]))
      for _ in 0..<6 { actor.advance(0.1,player:[38,-12],blockers:blockers) }
      samples.append(("guest-"+String(index),actor))
    }
    let renderer = try QuarterPlayRenderer(layout:KavyaBungalow.layout,art:DistrictDecoration.roomAwning(),
                                           appearance:QuarterAppearance(),occluders:.empty)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,width:960,height:540,mipmapped:false)
    descriptor.usage = .renderTarget; descriptor.storageMode = .shared
    let export = try SmokeFrameExport(path:directory)
    for (name,snapshot) in samples {
      var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
      session.scene.player.position = [50,-3]
      session.bungalowNeighbors = snapshot
      let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:descriptor))
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      let guestIndex = name.hasPrefix("guest-") ? (Int(name.suffix(1)) ?? 0) : 0
      let point = snapshot.people[guestIndex].position
      let view = name.hasPrefix("guest-")
        ? QuarterViewpoint(eye:[point.x+0.85,1.35,point.y+1.5],target:[point.x,1.05,point.y])
        : name.hasPrefix("sprint")
        ? QuarterViewpoint(eye:[point.x+0.3,1.40,point.y+2.1],target:[point.x,0.95,point.y])
        : name == "side"
          ? QuarterViewpoint(eye:[43.65,1.40,-3.85],target:[42.52,0.90,-6.10])
          : QuarterViewpoint(eye:[45.65,1.55,-5.35],target:[42.52,0.93,-6.10])
      try renderer.encode(session,into:target,command:command,observation:view)
      command.commit(); command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      var pixels = [UInt32](repeating:0,count:960*540)
      pixels.withUnsafeMutableBytes { target.getBytes($0.baseAddress!,bytesPerRow:960*4,from:MTLRegionMake2D(0,0,960,540),mipmapLevel:0) }
      try export.write(pixels,width:960,height:540,name:name+".png")
    }
  }

  func testGuestReopensLivingDoorToLeaveWithoutCrossingIt() {
    var social = BungalowNeighbors()
    let blockers = KavyaBungalow.layout.pedestrianObstacles + BungalowDoors().blockers
    for _ in 0..<3 {
      XCTAssertNotNil(social.talk(0,player:[35,-10]))
      for _ in 0..<41 { social.advance(0.1,player:[35,-10],blockers:blockers) }
    }
    XCTAssertNotNil(social.invite(0))
    for _ in 0..<1200 where social.people[0].seatPhase != .seated {
      social.advance(0.1,player:[38,-12],blockers:blockers)
    }
    XCTAssertEqual(social.people[0].seatPhase,.seated)
    var session = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false)
    session.bungalowNeighbors = social
    session.scene.player.position = [38,-12]
    session.bungalowDoors.toggle(.living)
    for _ in 0..<60 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertLessThan(session.bungalowDoors.progress(.living),0.01)
    for _ in 0..<4000 where session.bungalowNeighbors.people[0].visit != .walking {
      session.advance(StreetSimulation.fixedStep)
    }
    XCTAssertEqual(session.bungalowNeighbors.people[0].visit,.walking)
    XCTAssertGreaterThan(session.bungalowDoors.progress(.living),0.99)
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
