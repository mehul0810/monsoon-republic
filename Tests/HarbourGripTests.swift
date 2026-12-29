import AegisCore
import MonsoonAssets
import MonsoonMissions
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class HarbourGripTests: XCTestCase {
  func testBothActorsShareAHandleAndKeepTheOppositeArmFree() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let url = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:url,useHighFidelityHero:false)
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let rig = actor.motion.skeleton
      let other = name == "idris"
      let aim = V3(other ? -0.154 : 0.154,1.16,0.40)
      for i in 0..<16 {
        let t = Float(i)/16
        let input = RegionalSkeletalMotion.Input(idlePhase:t)
        let source = try XCTUnwrap(actor.motion.pose(input:input))
        let transfer = try XCTUnwrap(HarbourGrip(actor.motion,input:input,
          action:.flask(recipient:other,reach:aim,amount:1)))
        XCTAssertLessThan(simd_distance(transfer.contact,aim),0.001)
        let globals = try XCTUnwrap(rig.globalMatrices(for:transfer.pose))
        let wrist = other ? 13 : 9
        let elbow = globals[wrist-1].columns.3
        let hand = globals[wrist].columns.3
        let forearm = simd_normalize(hand-elbow)
        let palm = simd_normalize(V4(transfer.contact,1)-hand)
        XCTAssertGreaterThan(simd_dot(forearm,palm),0.80,"Excessive wrist bend for \(name) at \(t)")
        let before = try XCTUnwrap(rig.globalMatrices(for:source))
        for joint in [1,4,5,other ? 9 : 13,other ? 29 : 44,16,20] {
          XCTAssertLessThan(simd_distance(globals[joint].columns.3,before[joint].columns.3),0.00001)
        }
        for gait: Float in [0,1,2] {
          let walk = RegionalSkeletalMotion.Input(cycle:t,weight:1,gait:gait,idlePhase:t)
          let carry = try XCTUnwrap(HarbourGrip(actor.motion,input:walk,
            action:.flask(recipient:other,reach:nil,amount:0)))
          XCTAssertGreaterThan(carry.contact.y-0.32,0.30)
          XCTAssertGreaterThan(abs(carry.contact.x),0.22)
        }
      }
    }
  }

  func testPartialRunAndFlaskBlendKeepArmPathsContinuous() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let url = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:url,useHighFidelityHero:false)
    for name in ["kavya","idris"] {
      let motion = try XCTUnwrap(cast.actors[name]).motion
      let recipient = name == "idris"
      let wrist = recipient ? 13 : 9
      for cycle: Float in [0,0.25,0.5,0.75] {
        var prior: V3?
        for i in 0...60 {
          let t = Float(i)/60
          let input = RegionalSkeletalMotion.Input(cycle:cycle,weight:1-t,gait:1-t)
          let grip = try XCTUnwrap(HarbourGrip(motion,input:input,
            action:.flask(recipient:recipient,reach:nil,amount:0,blend:t)))
          let m = try XCTUnwrap(motion.skeleton.globalMatrices(for:grip.pose))
          let p = m[wrist].columns.3
          let point = V3(p.x,p.y,p.z)
          if let prior { XCTAssertLessThan(simd_distance(point,prior),0.04,name) }
          prior = point
        }
      }
    }
  }

  @MainActor func testCheckingThePhoneDoesNotMoveTheFlaskOrReplaceTheActor() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion", extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    let actor = try XCTUnwrap(cast.actors["kavya"])
    let rig = actor.motion.skeleton
    for i in 0...24 {
      let weight = Float(i)/24
      let carry = try XCTUnwrap(HarbourGrip(actor.motion,input:.init(idlePhase:weight),
                                            action:.flask(recipient:false,reach:nil,amount:0)))
      let original = try XCTUnwrap(rig.globalMatrices(for:carry.pose))
      let paired = try XCTUnwrap(DeliveryHandset(actor.motion,holding:carry.pose,weight:weight))
      let result = try XCTUnwrap(rig.globalMatrices(for:paired.pose))
      for j in [1,4,5,7,8,9,22,28,29] {
        XCTAssertEqual(original[j].columns.3,result[j].columns.3)
      }
      XCTAssertEqual(paired.socket.determinant,1,accuracy:0.0001)
      if weight == 1 {
        let local = try XCTUnwrap(KavyaSkeletalPlayer.phoneTransform(socket:paired.socket,weight:1))
        let p = local*V4(PhoneProp.center,1)
        XCTAssertLessThan(simd_distance(p,V4(-0.183,1.214,0.355,1)),0.025)
        let screen = local*V4(PhoneProp.facing,0)
        let view = simd_normalize(V4(0,1.54,0.12,1)-p)
        XCTAssertGreaterThan(simd_dot(screen,view),0.99)
      }
    }
  }

  func testRiggerStepsToHandleAndReturnsToTheSameDeckPosition() throws {
    let p = SIMD2<Float>(2144,381.2)
    let q = p + [0,1.8]
    let exchange = try XCTUnwrap(ChaiExchange(from:p,to:q,at:3))
    XCTAssertEqual(exchange.offset(at:0),0)
    XCTAssertEqual(exchange.offset(at:ChaiExchange.end),0)
    XCTAssertEqual(exchange.weight(ChaiExchange.transfer),1)
    let near = q - exchange.direction*exchange.offset(at:ChaiExchange.transfer)
    let point = SIMD2(exchange.grip.x,exchange.grip.z)
    XCTAssertEqual(simd_distance(p,near),0.88,accuracy:0.0005)
    for actor in [p,near] {
      XCTAssertLessThan(simd_distance(point,actor),0.47)
    }
    XCTAssertNil(ChaiExchange(from:p,to:p,at:3))
    XCTAssertNil(ChaiExchange(from:p,to:q+[0,1],at:3))
  }

  func testWorkingTailReachesTheRealHandThenClearsOnReleaseOrInterruption() throws {
    var run = HarbourRun()
    run.accept()
    run.handOver()
    let line = HarbourRun.Line.stern
    let hand = Mooring.post(line)+[0.17,0.40,-0.80]
    for _ in 0..<42 { run.tick(1/60,holding:line) }
    let tail = Mooring.movement(run,hand:hand)
    XCTAssertEqual(tail.count,4)
    let end = try XCTUnwrap(tail.last)
    XCTAssertLessThan(simd_distance(end*V4(0,1,0,1),V4(hand,1)),0.0005)
    run.interrupt()
    XCTAssertTrue(Mooring.movement(run,hand:hand).isEmpty)
    for _ in 0..<75 { run.tick(1/60,holding:line) }
    for _ in 0..<55 {
      let coils = Mooring.movement(run,hand:hand)
      XCTAssertEqual(coils.count,10)
      for link in coils { XCTAssertTrue(link.determinant.isFinite && link.determinant>0) }
      run.tick(1/60,holding:nil)
    }
    for _ in 0..<5 { run.tick(1/60,holding:nil) }
    XCTAssertTrue(Mooring.movement(run,hand:hand).isEmpty)
    XCTAssertNil(Mooring.link(hand,hand,radius:0.035))
    XCTAssertNil(Mooring.link(hand,hand+[0,1,0],radius:.nan))
  }
}
