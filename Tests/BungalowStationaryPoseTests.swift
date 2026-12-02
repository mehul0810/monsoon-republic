import AegisCore
import Metal
import MonsoonAssets
import MonsoonWorld
import simd
import XCTest
@testable import MonsoonApplication

final class BungalowStationaryPoseTests: XCTestCase {
  private func tick(_ s: inout QuarterSession, _ count: Int) {
    for _ in 0..<count { s.advance(StreetSimulation.fixedStep) }
  }
  private func player(urge: Float = 0.4) -> QuarterSession {
    var s = QuarterSession(KavyaBungalow.layout,phoneAvailable:false,experimentalPhysics:false,
                           hygiene:BungalowHygiene(urge:urge))
    s.scene.player.position = [38,-20]
    s.yaw = .pi / 2; s.facing = .pi / 2
    return s
  }
  private func tap(_ key: UInt16, session: inout QuarterSession) {
    session.input.key(key,pressed:true)
    session.advance(StreetSimulation.fixedStep)
    session.input.key(key,pressed:false)
  }

  func testEachPoseHoldsAndReversesFromRealKeyEvents() {
    for kind in BungalowStationaryPose.Kind.allCases {
      var session = player()
      tap(kind.key,session:&session)
      tick(&session,100)
      XCTAssertEqual(session.stationaryPose.active,kind)
      XCTAssertEqual(session.stationaryPose.progress,1,accuracy:0.0001)
      XCTAssertEqual(session.homePerformance.clip,kind.clip)
      XCTAssertEqual(session.homePerformance.time,1.5,accuracy:0.0001)
      tap(kind.key,session:&session)
      tick(&session,100)
      XCTAssertTrue(session.stationaryPose.isNeutral)
      XCTAssertEqual(session.homePerformance.clip,.idle)
    }
  }

  func testMovementAndEmergencyReturnToStandingBeforeActing() {
    var session = player()
    tap(BungalowStationaryPose.Kind.handsKnees.key,session:&session)
    tick(&session,100)
    let origin = session.scene.player.position
    session.input.key(13,pressed:true)
    tick(&session,30)
    XCTAssertEqual(session.scene.player.position,origin)
    XCTAssertFalse(session.stationaryPose.isNeutral)
    tick(&session,85)
    XCTAssertTrue(session.stationaryPose.isNeutral)
    XCTAssertGreaterThan(simd_distance(origin,session.scene.player.position),0.1)

    var urgent = player()
    tap(BungalowStationaryPose.Kind.bendForward.key,session:&urgent)
    tick(&urgent,100)
    urgent.performHomeAction(.emergencyRelief)
    XCTAssertNil(urgent.activeHomeAction)
    tick(&urgent,110)
    XCTAssertTrue(urgent.stationaryPose.isNeutral)
    XCTAssertEqual(urgent.activeHomeAction,.emergencyRelief)
  }

  func testPoseSwitchReturnsThroughStandingAndMissingPackKeysAreConsumed() {
    var session = player()
    tap(BungalowStationaryPose.Kind.bendForward.key,session:&session)
    tick(&session,100)
    tap(BungalowStationaryPose.Kind.bendBackward.key,session:&session)
    tick(&session,50)
    XCTAssertEqual(session.stationaryPose.active,.bendForward)
    tick(&session,60)
    XCTAssertEqual(session.stationaryPose.active,.bendBackward)
    var controls = BungalowKeyControls(clips:[],layers:[],expressions:[])
    var noPack = player()
    XCTAssertTrue(controls.press(BungalowStationaryPose.Kind.bendForward.key,in:&noPack))
    tick(&noPack,100)
    XCTAssertTrue(noPack.stationaryPose.isNeutral)
  }
  func testPackedPosesRenderInNativeGame() throws {
    guard let pack = ProcessInfo.processInfo.environment["MONSOON_KAVYA_HOME"],
          let output = ProcessInfo.processInfo.environment["MONSOON_POSE_QA"] else {
      throw XCTSkip("Requires an authored pack and a disposable capture directory")
    }
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil,"Requires Metal")
    let layout = KavyaBungalow.layout
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.roomAwning(),
      appearance:QuarterAppearance(),occluders:.empty,homePackDirectory:URL(fileURLWithPath:pack,isDirectory:true))
    let export = try SmokeFrameExport(path:output)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,width:1024,height:576,mipmapped:false)
    descriptor.storageMode = .shared; descriptor.usage = .renderTarget
    let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:descriptor))
    for kind in BungalowStationaryPose.Kind.allCases {
      var session = player()
      var controls = BungalowKeyControls(clips:BungalowStationaryPose.clipIDs,layers:[],expressions:[])
      XCTAssertFalse(controls.press(kind.key,in:&session))
      tap(kind.key,session:&session)
      tick(&session,100)
      XCTAssertEqual(session.homePerformance.clip,kind.clip)
      let p = session.scene.player.position
      let view = QuarterViewpoint(eye:[p.x+0.25,1.12,p.y+2.5],
                                  target:[p.x,kind == .handsKnees ? 0.48 : 0.83,p.y])
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(session,into:target,command:command,observation:view)
      command.commit(); command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      XCTAssertEqual(renderer.sampledHomeClip,kind.rawValue)
      var pixels = [UInt32](repeating:0,count:1024*576)
      pixels.withUnsafeMutableBytes { target.getBytes($0.baseAddress!,bytesPerRow:1024*4,
        from:MTLRegionMake2D(0,0,1024,576),mipmapLevel:0) }
      try export.write(pixels,width:1024,height:576,name:kind.rawValue+".png")
    }
  }

}
