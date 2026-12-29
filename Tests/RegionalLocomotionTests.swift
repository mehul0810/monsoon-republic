import AegisCore
import MonsoonWorld
import MonsoonAssets
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalLocomotionTests: XCTestCase {
  func testGarmentAirflowUsesOnlyContinuousTravel() {
    var motion = RegionalLocomotion()
    let dt: Float = 1/60
    XCTAssertEqual(motion.garmentVelocity(to:[0.02,0],seconds:dt),.zero)
    _ = motion.advance(root:Pose(position:.zero,heading:0),seconds:dt,cycleDistance:1.4,
                       seedCycle:0,idleOffset:0,expectedWeight:1)
    XCTAssertEqual(motion.garmentVelocity(to:[2*dt,0],seconds:dt),[2,0])
    XCTAssertEqual(motion.garmentVelocity(to:[8,4],seconds:dt),.zero)
    XCTAssertEqual(motion.garmentVelocity(to:[0.02,0],seconds:0),.zero)
    XCTAssertEqual(motion.garmentVelocity(to:[0.02,0],seconds:0.2),.zero)
  }

  func testSteadyWalkMatchesDistanceAndStopsWithoutMarching() {
    var motion = RegionalLocomotion()
    let dt: Float = 1/60, length: Float = 1.4
    var root = Pose(position: .zero, heading: 0)
    _ = motion.advance(root: root, seconds: dt, cycleDistance: length,
                       seedCycle: 0, idleOffset: 0.4, expectedWeight: 1)
    for _ in 0..<120 {
      root.position.y -= dt
      _ = motion.advance(root: root, seconds: dt, cycleDistance: length,
                         seedCycle: 0, idleOffset: 0.4, expectedWeight: 1)
    }
    let before = motion.sample
    root.position.y -= dt
    let after = motion.advance(root: root, seconds: dt, cycleDistance: length,
                              seedCycle: 0, idleOffset: 0.4, expectedWeight: 1)
    XCTAssertEqual((after.cycle-before.cycle+1).truncatingRemainder(dividingBy: 1), dt/length, accuracy: 0.0001)
    for _ in 0..<60 {
      _ = motion.advance(root: root, seconds: dt, cycleDistance: length,
                         seedCycle: 0, idleOffset: 0.4, expectedWeight: 1)
    }
    XCTAssertEqual(motion.sample.cycle, after.cycle)
    XCTAssertEqual(motion.sample.weight, 0)
  }
  func testPivotStepsHaveContinuousPhaseAndReentryDoesNotAnimateTeleport() {
    var motion = RegionalLocomotion()
    let dt: Float = 1/60
    var root = Pose(position: .zero, heading: .pi - 0.01)
    _ = motion.advance(root: root, seconds: dt, cycleDistance: 1.4,
      seedCycle: 0.1, idleOffset: 0, expectedWeight: 0)
    root.heading = -.pi + 0.01
    let seam = motion.advance(root: root, seconds: dt, cycleDistance: 1.4,
      seedCycle: 0.1, idleOffset: 0, expectedWeight: 0)
    XCTAssertLessThan(seam.cycle - 0.1, 0.02)
    for _ in 0..<60 {
      root.heading += dt * 2
      _ = motion.advance(root: root, seconds: dt, cycleDistance: 1.4,
        seedCycle: 0.1, idleOffset: 0, expectedWeight: 0)
    }
    XCTAssertGreaterThan(motion.sample.weight, 0.1)
    XCTAssertGreaterThan(motion.sample.turn, 0.5)
    root.position += SIMD2(100, 100)
    let moved = motion.advance(root: root, seconds: dt, cycleDistance: 1.4,
      seedCycle: 0.7, idleOffset: 0.4, expectedWeight: 1)
    XCTAssertEqual(moved.cycle, 0.7, accuracy: 0.00001)
    XCTAssertEqual(moved.weight, 0)
  }
  func testPhotoCastSupportContactDuringStartsStopsAndTurns() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya-photo")
    let url = try DistrictDecoration.quarterResource("kavya-photo", extension: "feet")
    let rig = try XCTUnwrap(QuarterFootContact.read(from: url, vertices: mesh.vertices.count, hasSamples: true))
    struct Contact {
      let phase, support: Float
      let raw, fitted: V3
    }
    func soles(_ s: QuarterSession) -> [Contact] {
      let p = s.scene.player.position
      let ground = QuarterSession.floor(at: p)
      var model = simd_float4x4(simd_quatf(angle: .pi-s.facing, axis: [0,1,0]))
      model.columns.3 = [p.x, ground, p.y, 1]
      let result = rig.solve(s, model:model, floorHeight:ground)
      let gait = QuarterGaitSample(s)
      var corrected = model
      corrected.columns.3.y += result.hipOffset
      func xyz(_ v: V4) -> V3 { [v.x,v.y,v.z] }
      return (0..<2).map { leg in
        let stance = rig.stance(leg,s)
        let phase = gait.phase(of:leg)
        // Keep the same contact patch throughout each consecutive interval.
        let point = phase < gait.support * 0.40 ? stance.heel : stance.toe
        let shoe = leg == 0 ? result.fit.leftShoe : result.fit.rightShoe
        return Contact(phase:phase, support:gait.support, raw:xyz(model*V4(point,1)),
                       fitted:xyz(corrected*shoe*V4(point,1)))
      }
    }
    var totalRaw: Float = 0, totalFitted: Float = 0, samples = 0
    for warmup in [36, 49, 65, 80] {
      var s = QuarterSession(try DistrictLayout.loadRegion())
      s.scene.player.position = [-1,34]
      s.yaw = 0; s.facing = 0
      s.input.key(13,pressed:true)
      for _ in 0..<warmup { s.advance(1/60) }
      var previous = soles(s)
      s.input.key(13,pressed:false)
      s.input.key(warmup.isMultiple(of:2) ? 2 : 1,pressed:true)
      for frame in 0..<54 {
        if frame == 32 { s.input.clear() }
        s.advance(1/60)
        let current = soles(s)
        for (a,b) in zip(previous,current) where
          a.phase < a.support && b.phase < b.support && b.phase >= a.phase &&
          (a.phase < a.support * 0.40) == (b.phase < b.support * 0.40) && s.stride > 0.15 {
          totalRaw += simd_distance(a.raw,b.raw)
          totalFitted += simd_distance(a.fitted,b.fitted)
          samples += 1
        }
        previous = current
      }
    }
    print("Regional photo support travel | \(samples) intervals | raw=\(totalRaw) fitted=\(totalFitted) metres")
    XCTAssertGreaterThan(samples, 50)
    XCTAssertLessThan(totalFitted,totalRaw)
  }

  func testRegionalNativeInputRouteStillCompletesWithNewPace() throws {
    var labels = Set<String>()
    try QuarterMotionQA.replay(layout: DistrictLayout.loadRegion(), route: .through) { _, label in
      if let label { labels.insert(label) }
    }
    XCTAssertTrue(["threshold","chai-ready","seated","drive","on-foot-again","restart"].allSatisfy(labels.contains))
  }

  func testRegionalPlayerAndNPCAnimationUseAcceptedSimulationSteps() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    let start = s.scene.player.position
    s.input.key(13, pressed: true)
    for _ in 0..<60 { s.advance(1/60) }
    XCTAssertGreaterThan(simd_distance(s.scene.player.position, start), 0.8)
    XCTAssertLessThan(simd_distance(s.scene.player.position, start), 1.3)
    XCTAssertGreaterThan(s.stride, 0.95)
    XCTAssertNotNil(s.actorMotion("street.mei"))
    s.input.key(13, pressed: false)
    for _ in 0..<60 { s.advance(1/60) }
    XCTAssertEqual(s.stride, 0)
    let phase = s.gait
    for _ in 0..<20 { s.advance(1/60) }
    XCTAssertEqual(s.gait, phase)
  }
  func testRegionalShelterIndexIncludesEveryAuthoredInterior() throws {
    let layout = try DistrictLayout.loadRegion()
    for (index,room) in layout.interiors {
      let center = (room.bounds.lower + room.bounds.upper) / 2
      XCTAssertTrue(PhotoCastPreview.sheltered(center,layout:layout),"Room \(index)")
    }
  }

  func testResidentRetainsRainAcrossVisibilityBoundary() throws {
    guard RegionalSkinnedCast.enabled else { throw XCTSkip("Legacy cast selected") }
    var s = QuarterSession(try DistrictLayout.loadRegion())
    s.weather.advance(44)
    let start = RegionalResident.roster[1].start
    s.scene.player.position = start + [0,5]
    for _ in 0..<120 { s.advance(1/60) }
    let wet = s.actorClimate("resident.1").rigUniforms.z
    XCTAssertGreaterThan(wet,0.3)
    s.scene.player.position = .zero
    s.advance(1/60)
    XCTAssertNil(s.actorMotion("resident.1"))
    s.scene.player.position = start + [0,5]
    s.advance(1/60)
    XCTAssertNotNil(s.actorMotion("resident.1"))
    XCTAssertGreaterThanOrEqual(s.actorClimate("resident.1").rigUniforms.z,wet)
  }

  func testRegionalRainFollowsActiveWearersAndResets() throws {
    guard RegionalSkinnedCast.enabled else { throw XCTSkip("Legacy cast selected") }
    var session = QuarterSession(try DistrictLayout.loadRegion())
    session.weather.advance(44)
    for _ in 0..<120 { session.advance(1/60) }
    XCTAssertGreaterThan(session.actorClimate("street.mei").rigUniforms.z,0.3)
    XCTAssertEqual(session.actorClimate("resident.0").uniforms,session.idrisClimate.uniforms)
    XCTAssertEqual(session.actorClimate("resident.0").rigUniforms,session.idrisClimate.rigUniforms)
    XCTAssertEqual(session.actorClimate("street.absent").rigUniforms,.zero)
    session.input.key(15,pressed:true)
    session.advance(1/60)
    XCTAssertEqual(session.restartCount,1)
    XCTAssertEqual(session.actorClimate("street.mei").rigUniforms,.zero)
  }

  func testFabricMoistureIsIndependentOfStepSizeAndRejectsInvalidTime() {
    var weather = QuarterWeather()
    weather.advance(44)
    var coarse = CastClimate(), fine = CastClimate()
    for covered in [false,true] {
      coarse.advance(weather:weather,covered:covered,dt:2)
      for _ in 0..<120 { fine.advance(weather:weather,covered:covered,dt:1/60) }
      XCTAssertEqual(coarse.moisture,fine.moisture,accuracy:0.000001)
    }
    let before = fine.uniforms
    for invalid: Float in [-1,0,.nan,.infinity,61] {
      fine.advance(weather:weather,covered:false,dt:invalid)
      XCTAssertEqual(fine.uniforms,before)
    }
  }
}
