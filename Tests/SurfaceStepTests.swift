import AegisCore
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class SurfaceStepTests: XCTestCase {
  func testRegionalFootfallsReachStereoAndStopOnFocusLossDriveAndReset() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    XCTAssertTrue(s.usesSurfaceAudio)
    s.scene.player.position = [-1,34]
    s.yaw = 0
    s.facing = 0
    for _ in 0..<30 { s.advance(1/60) }
    XCTAssertNil(s.teaStudy.latest)
    s.input.key(13,pressed:true)
    for _ in 0..<60 {
      s.advance(1/60)
      if s.teaStudy.latest != nil { break }
    }
    let cue = try XCTUnwrap(s.teaStudy.latest)
    XCTAssertEqual(cue.action, .walk)
    XCTAssertEqual(cue.wetness, 0)
    var mixer = TeaSound()
    let pcm = try mixer.block(s)
    XCTAssertTrue(pcm.contains { $0 != 0 })
    var driver = s
    driver.scene.driving = true
    driver.advance(1/60)
    XCTAssertNil(driver.teaStudy.latest)
    var reset = s
    reset.input.reset = true
    reset.advance(1/60)
    XCTAssertEqual(reset.restartCount, 1)
    XCTAssertNil(reset.teaStudy.latest)
    s.focusLost()
    XCTAssertNil(s.teaStudy.latest)
    var resumed = TeaSound()
    XCTAssertTrue(try resumed.block(s).allSatisfy { $0 == 0 })
  }

  func testFocusLossSilencesAmbienceUntilTheFirstAcceptedTick() throws {
    var s = QuarterSession(try DistrictLayout.loadRegion())
    s.scene.player.position = [-1,34]
    s.weather.advance(60)
    var mixer = TeaSound()
    XCTAssertTrue(try mixer.block(s).contains { $0 != 0 })
    s.focusLost()
    for _ in 0..<2 {
      s.advance(0)
      let samples = try mixer.block(s)
      XCTAssertEqual(samples.count,TeaSound.rate/60*2)
      XCTAssertTrue(samples.allSatisfy { $0 == 0 })
    }
    s.advance(1/60)
    XCTAssertTrue(try mixer.block(s).contains { $0 != 0 })
    XCTAssertNil(s.teaStudy.latest)
  }

  func testRegionalStormRunAndLandingUseShelterAtContact() throws {
    let layout = try DistrictLayout.loadRegion()
    var s = QuarterSession(layout)
    s.scene.player.position = [-1,34]
    s.yaw = 0
    s.facing = 0
    s.weather.advance(60)
    s.input.shift = true
    s.input.key(13,pressed:true)
    for _ in 0..<120 {
      s.advance(1/60)
      if s.teaStudy.latest?.action == .run { break }
    }
    let run = try XCTUnwrap(s.teaStudy.latest)
    XCTAssertEqual(run.action, .run)
    XCTAssertEqual(run.wetness, 1)
    s.input.jump = true
    var landings = Set<UInt64>()
    for _ in 0..<90 {
      s.advance(1/60)
      if s.jumpHeight > 0 { XCTAssertNil(s.teaStudy.latest) }
      if let cue = s.teaStudy.latest, cue.action == .land {
        XCTAssertEqual(cue.wetness, 1)
        landings.insert(cue.id)
      }
    }
    XCTAssertEqual(landings.count, 1)
    let rooms: [SIMD2<Float>] = [[14,5]] + RegionalAtlas.CoastMarket.openShops.map { [$0,277] }
    for room in rooms {
      var indoor = QuarterSession(layout)
      indoor.scene.player.position = room
      indoor.weather.advance(60)
      indoor.input.key(13,pressed:true)
      for _ in 0..<60 {
        indoor.advance(1/60)
        if indoor.teaStudy.latest != nil { break }
      }
      XCTAssertEqual(try XCTUnwrap(indoor.teaStudy.latest).wetness, 0, "Room at \(room)")
    }
  }

  func testFootfallMixAndNoDuplicatePlayback() throws {
    func output(_ surface: SurfaceStep.Material, _ wet: Float, distance: Float = 0) throws -> [SIMD2<Float>] {
      var contact = SurfaceStep(seed:5)
      let cue = try XCTUnwrap(contact.contact(id:1,grounded:true,at:.zero,heading:0,
        material:surface,wetness:wet,force:1,footwear:.hard,action:.walk))
      var voice = StepVoice()
      var result = [SIMD2<Float>]()
      for _ in 0..<7 {
        var block = Array(repeating: SIMD2<Float>.zero,count:TeaSound.rate/60)
        voice.mix(cue,listener:[0,distance],right:[1,0,0],into:&block)
        result += block
      }
      XCTAssertTrue(result.suffix(400).allSatisfy { $0 == .zero })
      return result
    }
    let dry = try output(.stone,0)
    XCTAssertTrue(dry == (try output(.stone,0)))
    XCTAssertTrue(dry != (try output(.timber,0)))
    XCTAssertTrue(dry != (try output(.stone,1)))
    let far = try output(.stone,0,distance:8)
    func power(_ block: [SIMD2<Float>]) -> Float { block.reduce(0) { $0 + $1.x * $1.x } }
    XCTAssertGreaterThan(power(dry),power(far))
  }

  func testRegionalTransferFollowsFootfallWithoutEnablingTheShopStudy() throws {
    let layout = try DistrictLayout.loadRegion()
    for storm in [false,true] {
      var seen = Set<UInt64>(), indoor: [Float] = []
      var u = PlayUniform()
      try QuarterMotionQA.replay(layout:layout,route:.through,storm:storm,eachStep: { state, _ in
        let study = state.teaStudy
        guard let cue = study.latest, seen.insert(cue.id).inserted else { return }
        study.applyTracks(to:&u)
        XCTAssertEqual(u.teaStudy, [0,0,0,Float(min(8,study.trail.marks.count))])
        XCTAssertEqual(u.teaPeople, .zero)
        if !storm { XCTAssertEqual(u.teaStudy.w,0) }
        for (index,mark) in study.trail.marks.prefix(8).enumerated() {
          let data = index < 4 ? u.teaTracksA[index] : u.teaTracksB[index-4]
          XCTAssertEqual(data,[mark.center.x,mark.center.y,mark.heading,mark.strength])
          XCTAssertLessThanOrEqual(u.teaTrackBounds.x,mark.center.x-0.149)
          XCTAssertGreaterThanOrEqual(u.teaTrackBounds.w,mark.center.y+0.149)
          if mark.contactID == cue.id, mark.center.x > 9.5, mark.center.x < 18 {
            XCTAssertEqual(mark.center,cue.center)
            indoor.append(mark.strength)
          }
        }
      }) { _,_ in }
      XCTAssertFalse(seen.isEmpty)
      if storm {
        XCTAssertGreaterThan(indoor.count,3)
        XCTAssertGreaterThan(try XCTUnwrap(indoor.first),try XCTUnwrap(indoor.last))
      } else { XCTAssertTrue(indoor.isEmpty) }
      TeaStudy().applyTracks(to:&u)
      XCTAssertEqual(u.teaStudy.w,0)
      XCTAssertGreaterThan(u.teaTrackBounds.x,u.teaTrackBounds.z)
      XCTAssertGreaterThan(u.teaTrackBounds.y,u.teaTrackBounds.w)
    }
  }

  func testWetWalkUsesSameContactForSoundAndMarks() throws {
    guard TeaStudy.enabled else { throw XCTSkip("Set MR_TEA_REALISM=1 for the native contact route") }
    let layout = try DistrictLayout.loadQuarterFixture()
    var ids = Set<UInt64>(), matched = Set<UInt64>()
    try QuarterMotionQA.replay(layout:layout,route:.through,storm:true,eachStep: { state, _ in
      if let cue = state.teaStudy.latest {
        ids.insert(cue.id)
        if let mark = state.teaStudy.trail.marks.first(where: { $0.contactID == cue.id }) {
          XCTAssertEqual(mark.center,cue.center)
          matched.insert(cue.id)
        }
      }
    }) { _,_ in }
    XCTAssertFalse(matched.isEmpty)
    XCTAssertGreaterThan(ids.count,matched.count)
    print("Tea contacts",ids.count,"matched transfer events",matched.count)
  }
}
