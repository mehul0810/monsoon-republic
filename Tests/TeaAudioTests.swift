import AegisCore
import simd
import Foundation
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class TeaAudioTests: XCTestCase {
  @MainActor
  private final class Sink: TeaAudioOutput {
    var queued: [@MainActor @Sendable () -> Void] = []
    var blocks: [[Int16]] = []
    var stops = 0
    var available = true
    func enqueue(_ block: [Int16], consumed: @escaping @MainActor @Sendable () -> Void) -> Bool {
      queued.append(consumed)
      blocks.append(block)
      return true
    }
    func play() -> Bool { available }
    func stop() { stops += 1 }
  }

  @MainActor
  func testQueueIsBoundedAndStaleCallbacksCannotRefillAfterFocusLoss() throws {
    let sink = Sink()
    let audio = TeaAudio { sink }
    var session = QuarterSession(try DistrictLayout.loadQuarterFixture())
    session.weather.advance(60)
    audio.update(session, active: false)
    XCTAssertTrue(sink.blocks.isEmpty)
    for _ in 0..<20 { audio.update(session, active: true) }
    let count = TeaAudio.limit
    XCTAssertEqual(sink.blocks.count, count)
    let old = try XCTUnwrap(sink.queued.first)
    audio.update(session, active: false)
    XCTAssertEqual(sink.stops, 1)
    audio.update(session, active: true)
    old()
    audio.update(session, active: true)
    XCTAssertEqual(sink.blocks.count, 2 * count)
    XCTAssertEqual(sink.blocks.first, sink.blocks.dropFirst(count).first)
    let consume = try XCTUnwrap(sink.queued.last)
    consume()
    audio.update(session, active: true)
    XCTAssertEqual(sink.blocks.count, 2 * count + 1)
    audio.stop()
  }

  @MainActor
  func testSilentFailureRetriesAfterReset() throws {
    let sink = Sink()
    sink.available = false
    var attempts = 0
    let audio = TeaAudio { attempts += 1; return sink }
    let session = QuarterSession(try DistrictLayout.loadQuarterFixture())
    for _ in 0..<5 { audio.update(session, active: true) }
    XCTAssertEqual(attempts, 1)
    XCTAssertEqual(sink.stops, 1)
    sink.available = true
    audio.stop()
    audio.update(session, active: true)
    XCTAssertEqual(attempts, 2)
    XCTAssertEqual(sink.stops, 1)
    audio.stop()
  }

  func testRoomDelayUsesMetresAndCannotLeakBetweenRooms() {
    let room = Bounds([0,0],[3.43,6.86])
    let next = Bounds([10,0],[13.43,6.86])
    let empty = Array(repeating: SIMD2<Float>.zero, count: TeaSound.rate/60)
    var response = RegionalRoomSound()
    var impulse = empty
    impulse[0].x = 1
    response.apply(to: &impulse, bounds: room, enclosure: 1)
    XCTAssertEqual(impulse.firstIndex { $0.y > 0 }, 240)
    var switched = response
    var second = empty
    response.apply(to: &second, bounds: room, enclosure: 1)
    XCTAssertEqual(second.firstIndex { $0.x > 0 }, 137)
    var silent = empty
    switched.apply(to: &silent, bounds: next, enclosure: 1)
    XCTAssertEqual(silent, empty)
    var exit = empty
    exit[0].x = 1
    response.apply(to: &exit, bounds: nil, enclosure: 0)
    response.apply(to: &silent, bounds: room, enclosure: 1)
    XCTAssertEqual(silent, empty)
  }

  func testRegionalFootstepsReflectOnlyInsideRooms() throws {
    let layout = try DistrictLayout.loadRegion()
    let home = try XCTUnwrap(RegionalHomes.homes.first)
    XCTAssertEqual(InhabitedRooms.regionalBounds(at: home.aisle, layout: layout), home.interior.bounds)
    XCTAssertTrue(PhotoCastPreview.sheltered(SagarWorkShelter.center, layout: layout))
    XCTAssertNil(InhabitedRooms.regionalBounds(at: SagarWorkShelter.center, layout: layout))
    XCTAssertNil(InhabitedRooms.regionalBounds(at: [.nan,0], layout: layout))
    for location: SIMD2<Float> in [[-1,34],[14,5]] {
      var s = QuarterSession(layout)
      s.scene.player.position = location
      s.input.key(13,pressed:true)
      for _ in 0..<60 {
        s.advance(1/60)
        if s.teaStudy.latest != nil { break }
      }
      let cue = try XCTUnwrap(s.teaStudy.latest)
      var dry = Array(repeating: SIMD2<Float>.zero, count: TeaSound.rate/60)
      var voice = StepVoice()
      voice.mix(cue, listener: s.scene.controlledPose.position,
                right: [cos(s.yaw),0,sin(s.yaw)], into: &dry)
      let direct = dry.flatMap { [Int16($0.x*32767),Int16($0.y*32767)] }
      XCTAssertTrue(direct.contains { $0 != 0 })
      var mixer = TeaSound(living: false)
      let samples = try mixer.block(s)
      if location.x < 0 { XCTAssertEqual(samples, direct) }
      else { XCTAssertNotEqual(samples, direct) }
      // The dry voice ends after six blocks. A gain change alone cannot
      // produce a seventh block of sound in this otherwise silent scene.
      for _ in 0..<5 { _ = try mixer.block(s) }
      let tail = try mixer.block(s)
      XCTAssertEqual(tail.contains { $0 != 0 }, location.x > 0)
      XCTAssertTrue(mixer.pcm.isEmpty)
    }
  }

  func testSameLongitudeOutsideShopStillReceivesRain() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarterFixture())
    session.weather.advance(60)
    func energy(_ z: Float) throws -> Double {
      session.scene.player.position = [18.5,z]
      var mixer = TeaSound()
      let block = try mixer.block(session)
      return block.reduce(0.0) { $0 + Double($1) * Double($1) }
    }
    let inside = try energy(4.25)
    let outside = try energy(30)
    XCTAssertGreaterThan(inside, 0)
    XCTAssertGreaterThan(outside, inside * 10)
  }

  func testTapFollowsListenerHeadingWithoutGrowingReplay() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarterFixture())
    session.scene.player.position = [18.5,4.25]
    session.dispensing = true
    var mixer = TeaSound(), replay = TeaSound()
    func balance(_ yaw: Float) throws -> Double {
      session.yaw = yaw
      for _ in 0..<3 { _ = try mixer.block(session) }
      let block = try mixer.block(session)
      XCTAssertEqual(block.count, 800)
      var difference = 0.0
      for i in stride(from: 0, to: block.count, by: 2) {
        difference += abs(Double(block[i+1])) - abs(Double(block[i]))
      }
      return difference
    }
    XCTAssertGreaterThan(try balance(0), 0)
    XCTAssertLessThan(try balance(.pi), 0)
    XCTAssertTrue(mixer.pcm.isEmpty)
    mixer = TeaSound()
    let first = try mixer.block(session)
    try replay.append(session)
    XCTAssertEqual(first.withUnsafeBytes { Data($0) }, replay.pcm)
  }
}
