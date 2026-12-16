import Metal
import XCTest
@testable import MonsoonApplication

final class RegionalResolutionTests: XCTestCase {
  func testPressureRefusalHoldsNativeAndReducedDetail() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no Metal device") }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,
                                                              width:640,height:360,mipmapped:false)
    let output = try XCTUnwrap(device.makeTexture(descriptor:descriptor))
    let controller = RegionalResolution(device:device)
    XCTAssertNil(controller.select(output))
    controller.abandon(underPressure:true)
    XCTAssertEqual(controller.tier,.constrained)
    XCTAssertNil(controller.select(output))
    XCTAssertEqual(controller.tier,.constrained)
    controller.abandon()
    XCTAssertEqual(controller.tier,.full)
    XCTAssertNil(controller.select(output))
  }
}
