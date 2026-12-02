import Metal
import MonsoonAssets
import XCTest

final class WardrobeSkinMaterialTests: XCTestCase {
  func testSkinReflectanceAndAtlasCoverage() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let source = try String(contentsOf: DistrictDecoration.quarterResource("Quarter", extension: "metal"), encoding: .utf8)
    let probe = """
    kernel void skinProbe(device float *out [[buffer(0)]]) {
        // Legacy face and arm tiles encode the same half-strength specular sample.
        out[0] = wardrobeSkinF0(137./255.,true);
        out[1] = wardrobeSkinF0(157./255.,false);
        out[2] = wardrobeSkinF0(1.,true);
        out[3] = wardrobeSkinF0(0.,true);
        out[4] = wardrobeSkin(46,float2(.20,.18));
        out[5] = wardrobeSkin(46,float2(.50,.18));
        out[6] = wardrobeSkin(46,float2(.20,.88));
        out[7] = wardrobeSkin(46,float2(.87,.125));
        out[8] = wardrobeSkin(46,float2(.80,.30));
        out[9] = wardrobeSkin(47,float2(.87,.125));
        out[10] = wardrobeSkin(40,float2(.20,.18));
        out[11] = wardrobeSkin(45,float2(.20,.18));
    }
    """
    let library = try device.makeLibrary(source: source + "\n" + probe, options: nil)
    let pipeline = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "skinProbe")))
    let buffer = try XCTUnwrap(device.makeBuffer(length: 12 * MemoryLayout<Float>.stride, options: .storageModeShared))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(buffer, offset: 0, index: 0)
    let one = MTLSize(width: 1, height: 1, depth: 1)
    encoder.dispatchThreads(one, threadsPerThreadgroup: one)
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status, .completed)
    let samples = buffer.contents().bindMemory(to: Float.self, capacity: 12)
    XCTAssertEqual(samples[0], 0.025, accuracy: 0.001)
    XCTAssertEqual(samples[1], samples[0], accuracy: 0.001)
    XCTAssertEqual(samples[2], 0)
    XCTAssertEqual(samples[3], 0.0503, accuracy: 0.0002)
    XCTAssertEqual(Array(UnsafeBufferPointer(start: samples + 4, count: 8)), [1,1,1,0,0,1,0,0])
  }
}
