import AegisCore
import MonsoonMissions
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class HarbourRunTests: XCTestCase {
  func testRequiresDeliveryThenAnUninterruptedHoldAtEachEndInEitherOrder() {
    for first in HarbourRun.Line.allCases {
      let second: HarbourRun.Line = first == .bow ? .stern : .bow
      var job = HarbourRun()
      job.handOver()
      XCTAssertEqual(job.stage, .available)
      job.accept()
      for _ in 0..<100 { job.tick(1/60, holding: first) }
      XCTAssertEqual(job.stage, .delivering)
      XCTAssertEqual(job.progress, 0)
      job.handOver()
      job.accept()
      for _ in 0..<74 { job.tick(1/60, holding: first) }
      XCTAssertEqual(job.stage, .moored)
      job.tick(1/60, holding: nil)
      XCTAssertEqual(job.progress, 0)
      for _ in 0..<65 { job.tick(1/60, holding: second) }
      job.tick(1/60, holding: first)
      XCTAssertLessThan(job.progress, 0.02)
      for _ in 0..<74 { job.tick(1/60, holding: first) }
      XCTAssertFalse(job.attached(first))
      XCTAssertTrue(job.attached(second))
      for _ in 0..<140 { job.tick(1/60, holding: first) }
      XCTAssertEqual(job.launch.center, HarbourRun.origin)
      for dt: Float in [.nan, .infinity, 2, 0, -1] { job.tick(dt, holding: second) }
      XCTAssertEqual(job.progress, 0)
      for _ in 0..<75 { job.tick(1/60, holding: second) }
      XCTAssertEqual(job.stage, .departing)
      XCTAssertFalse(job.attached(second))
      XCTAssertEqual(job.launch.speed, 0)
      for _ in 0..<730 { job.tick(1/60, holding: nil) }
      XCTAssertEqual(job.stage, .complete)
      XCTAssertGreaterThan(job.launch.center.y, HarbourRun.origin.y + 10)
    }
  }

  func testHullStaysOverWaterThroughTheChannelAndDepartureIsBounded() {
    var job = HarbourRun()
    job.accept()
    job.handOver()
    for line in HarbourRun.Line.allCases {
      XCTAssertTrue(RegionalAtlas.passable(line.bollard - [0, 0.95], radius: 0.28))
      XCTAssertFalse(RegionalAtlas.passable(line.bollard, radius: 0.28))
      for _ in 0..<75 { job.tick(1/60, holding: line) }
    }
    for tick in 0..<8400 {
      let old = job.launch
      job.tick(1/60, holding: nil)
      let pose = job.launch
      XCTAssertLessThanOrEqual(simd_distance(old.center, pose.center), 0.068)
      if tick.isMultiple(of: 12) {
        let forward = SIMD2(cos(pose.heading),sin(pose.heading))
        for station: Float in [-11.5, 0, 11.5] {
          for side: Float in [-3, 3] {
            let v = pose.center + forward * station + SIMD2(-forward.y,forward.x) * side
            XCTAssertLessThan(RegionalAtlas.bank(v), 0)
            XCTAssertTrue(RegionalAtlas.bounds.contains(v))
          }
        }
      }
    }
    let far = job.launch.center
    job.tick(1/60, holding: nil)
    XCTAssertEqual(far, job.launch.center)
    XCTAssertGreaterThan(far.y, 900)
  }

  func testHullMotionPinsBothFairleadsAndWashFollowsTheStern() {
    var job = HarbourRun()
    job.accept()
    job.handOver()
    for line in HarbourRun.Line.allCases {
      for time: Float in [0,2.4,49,72,165,180] {
        let model = Mooring.hullTransform(job,weatherSeconds:time,rain:1)
        let end = model * V4(line == .bow ? 8 : -9,1.63,-2.45,1)
        XCTAssertLessThan(simd_distance(end,V4(Mooring.fairlead(line,launch:job.launch),1)),0.0005)
      }
      for _ in 0..<75 { job.tick(1/60,holding:line) }
    }
    var history = [HarbourRun.LaunchPose]()
    for i in 0...18 {
      let current = job.launch
      history.append(current)
      let (a,b) = Mooring.wash(job)
      for (k,age) in [0,1,2,3,4,6,8,11].enumerated() {
        let sample = k<4 ? a[k] : b[k-4]
        let prior = history[max(0,i-age)]
        let stern = prior.center - SIMD2(cos(prior.heading),sin(prior.heading))*11.5
        XCTAssertLessThan(simd_distance(SIMD2(sample.x,sample.y),stern),0.001)
        XCTAssertEqual(sample.z,Float(age))
        XCTAssertEqual(sample.w,prior.speed,accuracy:0.0002)
      }
      let model = Mooring.hullTransform(job,weatherSeconds:Float(i),rain:0.66)
      XCTAssertEqual(simd_determinant(model),1,accuracy:0.00001)
      XCTAssertLessThan(abs(model.columns.3.y-RegionalAtlas.waterLevel(current.center)),0.15)
      for _ in 0..<10 { job.tick(0.1,holding:nil) }
    }
    XCTAssertEqual(job.launch(secondsAgo:.nan).center,job.launch.center)
    XCTAssertEqual(job.launch(secondsAgo:-1).center,job.launch.center)
    XCTAssertEqual(job.launch(secondsAgo:99).center,HarbourRun.origin)
    for _ in 0..<1200 { job.tick(0.1,holding:nil) }
    XCTAssertEqual(job.launch.speed,0)
    XCTAssertGreaterThan(job.launch.center.y,900)
  }

  func testLaunchBoundsRespectEachProjectionAndSeparateTheHullFromItsLines() throws {
    var hull = QuarterStreetscape()
    hull.passengerLaunch()
    let hullBox = try XCTUnwrap(QuarterPlayRenderer.launchBounds(hull))
    let model = Mooring.hullTransform(HarbourRun(),weatherSeconds:3.5,rain:1)
    var view = matrix_identity_float4x4
    view.columns.3 = [-model.columns.3.x,-model.columns.3.y,-model.columns.3.z,1]
    XCTAssertFalse(hullBox.outside(view * model))
    // Camera looks away from the berth. The overhead sun still sees it,
    // while the reflection scissor only samples the left edge of the view.
    let centered = view
    view.columns.3.z += 20
    let camera = simd_float4x4(columns:([1,0,0,0],[0,1,0,0],[0,0,-1,-1],[0,0,-0.045,0]))
    XCTAssertTrue(hullBox.outside(camera * view * model))
    var sun = simd_float4x4(simd_quatf(angle:0.92,axis:[1,0,0]))
    sun.columns.3.z = -46
    let light = simd_float4x4(diagonal:[1/26,1/26,-1/92,1]) * sun * centered
    XCTAssertFalse(hullBox.outside(light * model))
    let crop = QuarterPlayRenderer.mirrorVisibility(light,scissor:.init(x:0,y:0,width:4,height:100),
                                                    width:100,height:100)
    XCTAssertTrue(hullBox.outside(crop * model))
    view.columns.0.x = .nan
    XCTAssertFalse(hullBox.outside(view * model))
    for end in HarbourRun.Line.allCases {
      var line = QuarterStreetscape()
      line.mooring(end)
      let box = try XCTUnwrap(QuarterPlayRenderer.launchBounds(line))
      for v in line.batches.values.joined() {
        let p = V3(v.p.x,v.p.y,v.p.z)
        XCTAssertGreaterThan((p-box.minimum).min(),0)
        XCTAssertGreaterThan((box.maximum-p).min(),0)
      }
      let post = Mooring.post(end)
      var close = matrix_identity_float4x4
      close.columns.3 = V4(-post,1)
      XCTAssertFalse(box.outside(close))
      var distant = model
      distant.columns.3.x += 100
      XCTAssertTrue(hullBox.outside(close * distant))
    }
    var unexpected = hull
    unexpected.batches[.districtLeaf] = hull.batches[.painted]
    XCTAssertNil(QuarterPlayRenderer.launchBounds(unexpected))
    XCTAssertNil(QuarterPlayRenderer.launchBounds(QuarterStreetscape()))
    hull.batches[.painted]?[0].p.x = .nan
    XCTAssertNil(QuarterPlayRenderer.launchBounds(hull))
  }

  func testLaunchFittingsAreFiniteAndBounded() throws {
    var kit = QuarterStreetscape()
    kit.passengerLaunch()
    let vertices = kit.batches.values.flatMap { $0 }
    XCTAssertLessThan(vertices.count * MemoryLayout<QuarterVertex>.stride,2 << 20)
    let box = try XCTUnwrap(QuarterPlayRenderer.launchBounds(kit))
    for v in vertices {
      let p = V3(v.p.x,v.p.y,v.p.z)
      XCTAssertGreaterThan((p-box.minimum).min(),0)
      XCTAssertGreaterThan((box.maximum-p).min(),0)
      XCTAssertTrue((-11.7...11.7).contains(v.p.x))
      XCTAssertTrue((-1.1...7.1).contains(v.p.y))
      XCTAssertLessThan(abs(v.p.z),3.2)
      XCTAssertEqual(simd_length(V3(v.n.x,v.n.y,v.n.z)),1,accuracy:0.0001)
    }
    let steel = try XCTUnwrap(kit.batches[.metal])
    for side: Float in [-1,1] {
      let shelf = steel.filter { abs($0.p.x-8)<0.32 && abs($0.p.y-1.54)<0.055 }
      XCTAssertTrue(shelf.contains { side*$0.p.z>2.48 })
      XCTAssertTrue(shelf.contains { side*$0.p.z<2 && side*$0.p.z>1.8 })
    }
  }

  func testAccessToEitherLineGoesAroundTheCrane() throws {
    let layout = try DistrictLayout.loadRegion()
    for line in HarbourRun.Line.allCases {
      let other: HarbourRun.Line = line == .bow ? .stern : .bow
      var p = other.bollard - [0,0.96]
      XCTAssertNotNil(QuayApproach.turn(from:p,to:line))
      for _ in 0..<3 {
        let turn = QuayApproach.turn(from:p,to:line)
        let q = turn ?? (line.bollard - [0,0.96])
        XCTAssertGreaterThanOrEqual(FollowCamera.clearDistance(from:p,toward:q,
          blockers:layout.pedestrianObstacles,padding:0.28),simd_distance(p,q)-0.01)
        p = q
        if turn == nil { break }
      }
      XCTAssertLessThan(simd_distance(p,line.bollard),1.1)
    }
  }

  func testRoadToDeckIsContinuouslyWalkableAndRampHasAGroundedSurface() throws {
    let layout = try DistrictLayout.loadRegion()
    for x: Float in [2149, 2150, 2151, 2152] {
      var last = RegionalAtlas.surface([x,365])
      for i in 1...140 {
        let p = SIMD2<Float>(x,365 + Float(i)*0.1)
        let height = RegionalAtlas.surface(p)
        XCTAssertTrue(RegionalAtlas.passable(p,radius:0.28), "\(p)")
        XCTAssertFalse(layout.pedestrianObstacles.contains { $0.contains(p,margin:0.28) })
        XCTAssertLessThan(abs(height-last),0.08)
        last = height
      }
    }
    let sector = QuarterStreetscape(region: RegionalAtlas.Sector(25,16))
    let asphalt = try XCTUnwrap(sector.batches[.asphalt])
    XCTAssertTrue(asphalt.contains { $0.p.x > 2154 && abs($0.p.z-365) < 0.5 && abs($0.p.y-2.061)<0.001 })
  }

  func testContinuousGameControlsFromVarshaToDepartureAndReset() throws {
    let layout = try DistrictLayout.loadRegion()
    let stop = try XCTUnwrap(TravelDestination.region.first { $0.id == "stop/Sagar Harbour" })
    var events: [String] = []
    try QuarterMotionQA.replay(layout:layout,route:.lastLaunch) { s, label in
      guard let label else { return }
      events.append(label)
      if label == "idris" { XCTAssertTrue(s.prioritizesQuay(over:stop)) }
      if label == "handle" {
        let handoff = try XCTUnwrap(s.chaiExchange)
        let idris = try XCTUnwrap(s.regionalLife.local.first { $0.index == 0 })
        XCTAssertFalse(try XCTUnwrap(s.flaskRecipient))
        XCTAssertEqual(handoff.weight(s.time-handoff.started),1)
        XCTAssertGreaterThan(s.greetingEyes.angles.y,0.04)
        XCTAssertGreaterThan(s.replyEyes.angles.y,0.04)
        XCTAssertLessThan(simd_distance(idris.pose.position,s.scene.player.position),1.1)
        XCTAssertEqual(s.harbourRun.stage,.delivering)
        // The handle must clear Kavya's torso in the actual follow view.
        let camera = QuarterViewpoint.follow(s,occluders:.empty)
        let eye = SIMD2(camera.eye.x,camera.eye.z)
        let grip = SIMD2(handoff.grip.x,handoff.grip.z)
        let ray = simd_normalize(grip-eye)
        let d = s.scene.player.position-eye
        XCTAssertGreaterThan(simd_length(d-ray*simd_dot(ray,d)),0.24)
      }
      if label == "handed-over" { XCTAssertTrue(try XCTUnwrap(s.flaskRecipient)) }
      if label == "reset" { XCTAssertNil(s.flaskRecipient); XCTAssertNil(s.chaiExchange) }
      if label == "channel" {
        XCTAssertFalse(s.prioritizesQuay(over:stop))
        XCTAssertEqual(s.harbourRun.stage,.complete)
      }
    }
    let order = ["prompt","chai-packed","seated","first-turn","east-road","parked","idris","stern-line",
                 "bow-line","leaving","channel","reset"]
    XCTAssertEqual(events.filter { order.contains($0) },order)
  }

  func testWalkingAwayKeepsTheChaiAndAllowsAnImmediateSecondAttempt() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    let dt = StreetSimulation.fixedStep
    func key(_ code: UInt16, _ ticks: Int) {
      s.input.key(code,pressed:true)
      for _ in 0..<ticks { s.advance(dt) }
      s.input.key(code,pressed:false)
    }
    s.scene.player.position = QuarterSession.servingStance
    key(3,160)
    key(14,1)
    let pose = RegionalResident.roster[0].scheduled(s.time)
    let away = SIMD2(sin(pose.heading),-cos(pose.heading))
    s.scene.player.position = pose.position+away*1.57
    s.facing = pose.heading + .pi
    s.yaw = pose.heading
    s.advance(dt)
    key(14,1)
    for _ in 0..<46 { s.advance(dt) }
    XCTAssertNotNil(s.chaiExchange)
    // Check before the original speaker glance would expire on its own.
    XCTAssertNotNil(s.greetingEyes.fixation)
    XCTAssertNotNil(s.replyEyes.fixation)
    var redirected = s
    redirected.look(dx:12,dy:0)
    for _ in 0..<10 { redirected.advance(dt) }
    XCTAssertNil(redirected.greetingEyes.fixation)
    XCTAssertNil(redirected.replyEyes.fixation)
    XCTAssertNil(redirected.replyingResident)
    XCTAssertNotNil(redirected.chaiExchange)
    XCTAssertNil(redirected.chaiExchange?.interrupted)
    var last = try XCTUnwrap(s.regionalLife.local.first { $0.index == 0 }).pose.position
    s.input.key(13,pressed:true)
    for i in 0..<106 {
      if i==36 { s.input.key(13,pressed:false) }
      s.advance(dt)
      let p = try XCTUnwrap(s.regionalLife.local.first { $0.index == 0 }).pose.position
      XCTAssertLessThan(simd_distance(p,last),0.05)
      XCTAssertEqual(s.flaskRecipient,false)
      XCTAssertEqual(s.harbourRun.stage,.delivering)
      last = p
    }
    XCTAssertNil(s.chaiExchange)
    XCTAssertNil(s.greetingEyes.fixation)
    XCTAssertNil(s.replyEyes.fixation)
    s.scene.player.position = last+away*1.45
    s.advance(dt)
    XCTAssertEqual(s.interaction.prompt,"E · Give Idris the chai")
    key(14,1)
    for _ in 0..<75 { s.advance(dt) }
    XCTAssertEqual(s.harbourRun.stage,.moored)
    XCTAssertEqual(s.flaskRecipient,true)
    key(13,55)
    XCTAssertEqual(s.harbourRun.stage,.moored)
    XCTAssertEqual(s.flaskRecipient,true)
  }

  func testDeliveryExpressionsAreStaggeredAndCancelWithTheHandoff() throws {
    var trade = try XCTUnwrap(ChaiExchange(from:.zero,to:[1,0],at:0))
    XCTAssertEqual(trade.acknowledgement(0,recipient:false),0)
    XCTAssertGreaterThan(trade.acknowledgement(0.5,recipient:false),0.25)
    XCTAssertEqual(trade.acknowledgement(0.5,recipient:true),0)
    XCTAssertGreaterThan(trade.acknowledgement(1,recipient:true),0.5)
    XCTAssertEqual(trade.acknowledgement(ChaiExchange.end,recipient:true),0)
    trade.interrupt(at:0.77)
    for recipient in [true,false] {
      let before = trade.acknowledgement(0.77,recipient:recipient)
      XCTAssertGreaterThan(before,trade.acknowledgement(0.92,recipient:recipient))
      XCTAssertEqual(trade.acknowledgement(trade.finishedAt,recipient:recipient),0)
    }
  }

  func testLastTickCanInterruptTheExchangeAndPhoneCannotReplaceTheHand() throws {
    let dt = StreetSimulation.fixedStep
    var s = QuarterSession(try DistrictLayout.loadRegion(),phoneAvailable:true)
    func key(_ code: UInt16, _ ticks: Int) {
      s.input.key(code,pressed:true)
      for _ in 0..<ticks { s.advance(dt) }
      s.input.key(code,pressed:false)
    }
    s.scene.player.position = QuarterSession.servingStance
    key(3,160)
    key(14,1)
    let pose = RegionalResident.roster[0].scheduled(s.time)
    let away = SIMD2(sin(pose.heading),-cos(pose.heading))
    s.scene.player.position = pose.position+away*1.52
    s.yaw = pose.heading
    s.advance(dt)
    key(14,1)
    let deal = try XCTUnwrap(s.chaiExchange)
    s.input.key(35,pressed:true)
    for _ in 0..<80 where s.time+Float(dt)<deal.started+ChaiExchange.transfer {
      s.advance(dt)
      XCTAssertFalse(s.phoneIsHeld)
      XCTAssertEqual(s.phonePoseWeight,0)
    }
    XCTAssertEqual(s.harbourRun.stage,.delivering)
    XCTAssertLessThanOrEqual(deal.started+ChaiExchange.transfer-s.time,Float(dt)+0.0001)
    s.input.key(35,pressed:false)
    for code in [UInt16(13),49] {
      var interrupted = s
      interrupted.input.key(code,pressed:true)
      interrupted.advance(dt)
      XCTAssertNotNil(interrupted.chaiExchange?.interrupted)
      XCTAssertEqual(interrupted.harbourRun.stage,.delivering)
      XCTAssertEqual(interrupted.flaskRecipient,false)
    }
    var blurred = s
    blurred.focusLost()
    blurred.advance(dt)
    XCTAssertEqual(blurred.harbourRun.stage,.delivering)
    XCTAssertEqual(blurred.flaskRecipient,false)
    for _ in 0..<2 { s.advance(dt) }
    XCTAssertEqual(s.harbourRun.stage,.moored)
  }

  func testServingAndHandOffRequireTheRealPromptsAndResetIsLocal() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    func key(_ code: UInt16, ticks: Int) {
      s.input.key(code, pressed: true)
      for _ in 0..<ticks { s.advance(StreetSimulation.fixedStep) }
      s.input.key(code, pressed: false)
    }
    s.scene.player.position = QuarterSession.servingStance
    XCTAssertFalse(s.offersDelivery)
    key(3, ticks: 160)
    XCTAssertTrue(s.offersDelivery)
    XCTAssertEqual(s.interaction.prompt, "E · Pack chai for Idris · Start The Last Launch")
    s.input.key(3, pressed:true)
    key(14, ticks: 1)
    for _ in 0..<135 { s.advance(StreetSimulation.fixedStep) }
    s.input.key(3, pressed:false)
    XCTAssertFalse(s.canServeTea)
    XCTAssertEqual(s.harbourRun.stage, .delivering)
    XCTAssertEqual(s.teaFill, 0)
    XCTAssertFalse(s.offersDelivery)
    // Arrange a resident encounter separately from the continuous driving replay.
    let pose = RegionalResident.roster[0].scheduled(s.time)
    s.scene.player.position = pose.position + SIMD2(sin(pose.heading), -cos(pose.heading)) * 1.5
    s.advance(StreetSimulation.fixedStep)
    XCTAssertEqual(s.interaction.prompt, "E · Give Idris the chai")
    key(14, ticks: 1)
    XCTAssertEqual(s.harbourRun.stage, .delivering)
    XCTAssertEqual(s.flaskRecipient,false)
    for _ in 0..<72 { s.advance(StreetSimulation.fixedStep) }
    XCTAssertEqual(s.flaskRecipient,true)
    XCTAssertEqual(s.harbourRun.stage, .moored)
    XCTAssertNil(s.reachableLine)
    s.scene.player.position = HarbourRun.Line.bow.bollard - [0, 1]
    s.yaw = 0
    key(3, ticks: 80)
    XCTAssertEqual(s.harbourRun.progress, 0)
    XCTAssertEqual(s.harbourAction,"Turn to face the bow bollard")
    s.yaw = .pi
    XCTAssertEqual(s.reachableLine, .bow)
    XCTAssertEqual(s.harbourAction,"Hold F · Release the bow line")
    key(3, ticks: 40)
    XCTAssertGreaterThan(s.harbourRun.progress, 0.4)
    s.focusLost()
    XCTAssertEqual(s.harbourRun.progress, 0)
    s.input.key(8, pressed: true)
    key(3, ticks: 80)
    XCTAssertTrue(s.harbourRun.attached(.bow))
    s.input.key(8, pressed: false)
    for _ in 0..<40 { s.advance(StreetSimulation.fixedStep) }
    key(3, ticks: 76)
    XCTAssertEqual(s.harbourRun.stage, .sternOnly)
    key(15, ticks: 1)
    XCTAssertEqual(s.harbourRun.stage, .available)
    XCTAssertEqual(s.harbourRun.launch.center, HarbourRun.origin)
    XCTAssertTrue(s.harbourRun.attached(.bow))
    XCTAssertEqual(s.teaFill, 0)
  }
}
