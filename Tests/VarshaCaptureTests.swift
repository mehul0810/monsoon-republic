import AegisAssets
import AegisCore
import AegisPlatform
import Foundation
import Metal
import MonsoonAssets
import MonsoonMissions
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class VarshaCaptureTests: XCTestCase {
  private enum Fault: Error { case stop }

  func testInterruptedBookmarkAndDivergentState() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let export = try SmokeFrameExport(path: folder.path)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try CheckpointStore(directory: folder)
    let layout = try DistrictLayout.loadQuarterFixture()
    var scene = StreetSimulation(layout: layout).snapshot
    var save = try VarshaCapture(.save, export: export)
    XCTAssertTrue(try save.shouldRender("chai-ready", scene: scene, stage: .driveToMarker))
    let first = try XCTUnwrap(store.load())
    let later = VarshaBookmark(.exit, scene, .complete)
    XCTAssertThrowsError(try store.save(JSONEncoder().encode(later),
      validate: { _ = try VarshaBookmark.decode($0) }, beforePublish: { throw Fault.stop })) {
      XCTAssertTrue($0 is Fault)
    }
    XCTAssertEqual(try store.load(), first)
    var restore = try VarshaCapture(.resume(folder.path), export: export)
    let initial = scene
    scene.player.position.x += 1
    XCTAssertThrowsError(try restore.shouldRender("chai-ready", scene: scene, stage: .driveToMarker))
    XCTAssertNotNil(restore.pending)
    XCTAssertTrue(try restore.shouldRender("chai-ready", scene: initial, stage: .driveToMarker))
    XCTAssertNil(restore.pending)
    XCTAssertTrue(try save.shouldRender("exit", scene: scene, stage: .complete))
    XCTAssertEqual(try VarshaBookmark.decode(XCTUnwrap(store.load())).point, .exit)
  }

  @MainActor func testDeviceReportAndFallback() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let report = NativeHardwareReport(device: device, screen: nil)
    let gpu = try XCTUnwrap(report.gpu)
    XCTAssertEqual(gpu.name, device.name)
    XCTAssertEqual(gpu.maximumBufferBytes, device.maxBufferLength)
    let os = ProcessInfo.processInfo.operatingSystemVersion
    XCTAssertEqual(report.macOSVersion, "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
    XCTAssertThrowsError(try VarshaCaptureHost.extent(.init(device: nil, screen: nil), budget: 16 << 20))
    XCTAssertThrowsError(try VarshaCaptureHost.extent(report, budget: 0))
    XCTAssertEqual(try VarshaCaptureHost.extent(report, budget: 5 << 20).0, 640)
    XCTAssertEqual(try VarshaCaptureHost.extent(report, budget: 16 << 20).0, 1024)
    print("HARDWARE",String(decoding: try JSONEncoder().encode(report), as: UTF8.self))
  }

  @MainActor func testRepeatedCaptureAndRelease() throws {
    guard ProcessInfo.processInfo.environment["MR_REPEAT_VARSHA"] == "1" else {
      throw XCTSkip("Opt in to ten offscreen renderer lifetimes with MR_REPEAT_VARSHA=1")
    }
    let layout = try DistrictLayout.loadQuarterFixture()
    let art = try DistrictDecoration.quarterArt()
    let appearance = try QuarterAppearance()
    let boxes = try DistrictDecoration.roomAwningCameraOccluders(for: DistrictDecoration.roomAwning())
    let host = VarshaCaptureHost()
    XCTAssertThrowsError(try host.run(make: { throw Fault.stop }) { _,_,_ in XCTFail() }) {
      XCTAssertTrue($0 is Fault)
    }
    XCTAssertTrue(host.idle)
    for lap in 0..<10 {
      weak var witness: QuarterPlayRenderer?
      try autoreleasepool {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let export = try SmokeFrameExport(path: url.path)
        defer { try? FileManager.default.removeItem(at: url) }
        let compact = lap == 0
        try host.run(make: {
          try QuarterPlayRenderer(layout: layout, art: art, appearance: appearance, occluders: boxes)
        }, budget: (compact ? 5 : 16) << 20) { renderer, width, height in
          witness = renderer
          XCTAssertFalse(host.idle)
          XCTAssertThrowsError(try host.run(make: { XCTFail(); throw Fault.stop }) { _,_,_ in XCTFail() }) {
            XCTAssertEqual($0 as? RuntimeSession<EngineRuntime>.StartError, .busy(.running))
          }
          XCTAssertEqual(width, compact ? 640 : 1024)
          XCTAssertEqual(height, compact ? 360 : 576)
          try QuarterMotionQA.run(renderer: renderer, layout: layout, width: width, height: height,
                                  export: export, study: .varshaRoute)
          XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url.path).count, 8)
          print("LAP",lap,width,height)
        }
      }
      XCTAssertTrue(host.idle)
      XCTAssertNil(witness)
    }
  }
}
