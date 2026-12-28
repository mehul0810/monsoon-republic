import Metal
import AegisCore
import MonsoonWorld
import MonsoonMissions
import XCTest
@testable import MonsoonApplication

final class RegionalResolutionTests: XCTestCase {
  func testLaunchCaptureOnlyAcceptsBoundedOutputSizes() throws {
    XCTAssertNil(try HarbourRunQA.outputSize(nil))
    XCTAssertEqual(try HarbourRunQA.outputSize("1080"),[1920,1080])
    XCTAssertEqual(try HarbourRunQA.outputSize("2160"),[3840,2160])
    for invalid in ["","0","-1","720","2161","99999999999999999"] {
      XCTAssertThrowsError(try HarbourRunQA.outputSize(invalid))
    }
  }

  func testLaunchMotionIncludesOwnershipChangesWithoutDoubleSampling() throws {
    let layout = try DistrictLayout.loadRegion()
    let shared = ["handle":"handoff","bow-line":"bow","bow-slack":"bow",
                  "stern-line":"stern","stern-slack":"stern"]
    var times = [String:[Float]](), owners = [Bool](), free = [String:[Bool]]()
    try QuarterMotionQA.replay(layout:layout,route:.lastLaunch,launchMotion:true) { state,label in
      guard let label, let group = shared[label] ?? (label.hasPrefix("motion-") ? String(label.dropFirst(7)) : nil) else { return }
      times[group,default:[]].append(state.time)
      if group == "handoff" { owners.append(try XCTUnwrap(state.flaskRecipient)) }
      for line in HarbourRun.Line.allCases where line.name == group {
        free[group,default:[]].append(!state.harbourRun.attached(line))
      }
    }
    XCTAssertEqual(times.mapValues { $0.count },["drive":90,"handoff":43,"stern":42,"bow":42,"departure":90])
    for window in times.values {
      for (a,b) in zip(window,window.dropFirst()) {
        XCTAssertEqual(b-a,Float(StreetSimulation.fixedStep),accuracy:0.0001)
      }
    }
    for changes in [owners,free["stern"] ?? [],free["bow"] ?? []] {
      XCTAssertEqual(changes.first,false)
      XCTAssertEqual(changes.last,true)
      XCTAssertEqual(zip(changes,changes.dropFirst()).filter { $0 != $1 }.count,1)
    }
  }

  func testPressureRefusalHoldsNativeAndReducedDetail() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,
                                                              width:640,height:360,mipmapped:false)
    descriptor.usage = [.renderTarget]
    let output = try XCTUnwrap(device.makeTexture(descriptor:descriptor))
    let controller = RegionalResolution(device:device)
    XCTAssertNil(controller.select(output))
    controller.abandon(underPressure:true)
    XCTAssertEqual(controller.tier,.constrained)
    XCTAssertNil(controller.select(output))
    XCTAssertEqual(controller.tier,.constrained)
    // A subsequent refusal does not prematurely recover pressure-reduced detail.
    controller.abandon()
    XCTAssertEqual(controller.tier,.constrained)
    XCTAssertNil(controller.select(output))
    descriptor.width = 800; descriptor.height = 450
    let resized = try XCTUnwrap(device.makeTexture(descriptor:descriptor))
    XCTAssertNil(controller.select(resized))
    XCTAssertEqual(controller.tier,.full)
  }
}
