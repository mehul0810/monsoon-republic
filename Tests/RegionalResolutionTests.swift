import Metal
import XCTest
@testable import MonsoonApplication

final class RegionalResolutionTests: XCTestCase {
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
