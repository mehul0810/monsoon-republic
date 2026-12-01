import Metal
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd

@testable import MonsoonApplication

final class TeaDaylightRenderingTests: XCTestCase {
  func testUploadedLobesAndDoorwayTransitionInMetal() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let field = try XCTUnwrap(VarshaTeaDaylight.load(layout: DistrictLayout.loadQuarter()))
    let textures = try TeaDaylightTextures(field: field, device: device)
    let shader = try DistrictDecoration.quarterResource("Quarter", extension: "metal")
    let probe = """
      kernel void readDaylight(texture3d<float> xy [[texture(0)]], texture3d<float> z [[texture(1)]],
                               constant float4 *params [[buffer(0)]], device float2 *out [[buffer(1)]],
                               uint id [[thread_position_in_grid]]) {
          constexpr sampler linear(coord::normalized,address::clamp_to_edge,filter::linear);
          float3 p=params[2+2*id].xyz, n=params[3+2*id].xyz;
          float3 uv=(p-params[0].xyz)/(params[1].xyz-params[0].xyz);
          out[id]=float2(openingVisibility(n,xy.sample(linear,uv),z.sample(linear,uv).xy),
                         teaRoomWeight(p,params[0],params[1]));
      }
      """
    let library = try device.makeLibrary(
      source: String(contentsOf: shader, encoding: .utf8) + "\n" + probe, options: nil)
    let pipeline = try device.makeComputePipelineState(
      function: XCTUnwrap(library.makeFunction(name: "readDaylight")))
    var params = [textures.minimum, textures.maximum]
    var expected: [Float] = []
    let cell = SIMD3<Int>(2, 4, 11)
    let dims = field.dimensions
    let fraction = (SIMD3<Float>(cell) + 0.5) / SIMD3<Float>(dims)
    let position = field.minimum + (field.maximum - field.minimum) * fraction
    let index = 4 * ((cell.z * dims.y + cell.y) * dims.x + cell.x)
    let axes: [V3] = [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]]
    for (i, axis) in axes.enumerated() {
      params += [V4(position, 0), V4(axis, 0)]
      expected.append(Float(i < 4 ? field.xy[index + i] : field.z[index + i - 4]) / 255)
    }
    let diagonal = simd_normalize(V3(-1, 1, 0))
    params += [V4(position, 0), V4(diagonal, 0)]
    expected.append((expected[1] + expected[2]) * 0.5)
    // Walk from outside across the jamb in 1 cm increments, then probe the roof.
    let outside = field.minimum.x - textures.minimum.w
    for i in 0...54 {
      params += [V4(outside + Float(i - 1) * 0.01, 1.5, 7, 0), V4(-1, 0, 0, 0)]
    }
    params += [V4(position.x, 3.56, position.z, 0), V4(0, -1, 0, 0)]
    let count = (params.count - 2) / 2
    let buffer = try XCTUnwrap(
      device.makeBuffer(
        length: count * MemoryLayout<SIMD2<Float>>.stride, options: .storageModeShared))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setTexture(textures.xy, index: 0)
    encoder.setTexture(textures.z, index: 1)
    params.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 0) }
    encoder.setBuffer(buffer, offset: 0, index: 1)
    encoder.dispatchThreads(
      MTLSize(width: count, height: 1, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status, .completed)
    let values = buffer.contents().bindMemory(to: SIMD2<Float>.self, capacity: count)
    for i in expected.indices {
      XCTAssertEqual(values[i].x, expected[i], accuracy: 0.002)
      XCTAssertEqual(values[i].y, 1)
    }
    let first = expected.count
    XCTAssertEqual(values[first].y, 0)
    for i in (first + 1)..<(count - 1) {
      let change = values[i].y - values[i - 1].y
      XCTAssertGreaterThanOrEqual(change, 0)
      XCTAssertLessThan(change, 0.03)
    }
    XCTAssertEqual(values[count - 2].y, 1)
    XCTAssertEqual(values[count - 1].y, 0)
  }
}
