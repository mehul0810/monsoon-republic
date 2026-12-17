import AegisCore
import AegisMetal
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
    let library = try QuarterShader.makeLibrary(device, extra: probe)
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

    // Cross the actual shop threshold under a changing sky. Compare the Metal
    // opening response against trilinear reconstruction from the authored bytes.
    typealias Probe = StreetDiffuseEnvironmentProbe
    func uniform(_ color: V3) throws -> Probe {
      try XCTUnwrap(Probe(width: 8, height: 4, linearRGB: Array(repeating: color, count: 32)))
    }
    let grey = V3(0.28,0.37,0.49), warm = V3(0.91,0.64,0.39)
    let a = try uniform(grey), b = try uniform(warm)
    let low = try XCTUnwrap(WorldPosition(meters: [Double(outside)-1,0,6]))
    let high = try XCTUnwrap(WorldPosition(meters: [Double(outside)+1,3,8]))
    let bytes = 8 * Probe.logicalUniformBytes
    func volume(_ budget: Int) -> DiffuseIrradianceVolume? {
      DiffuseIrradianceVolume(minimum: low, maximum: high, dimensions: [2,2,2],
        probes: [a,b,a,b,a,b,a,b], coefficientBudgetBytes: budget)
    }
    XCTAssertNil(volume(bytes - 1))
    let sky = try XCTUnwrap(volume(bytes))
    XCTAssertNil(sky.sample(at: try XCTUnwrap(low.offset(by: [-1,0,0]))))
    func visibility(_ point: V3) -> Float {
      let uv = (point - field.minimum) / (field.maximum - field.minimum)
      let grid = uv * V3(dims) - V3(repeating: 0.5)
      let base = SIMD3<Int>(floor(grid))
      let t = grid - V3(base)
      var result: Float = 0
      for i in 0..<8 {
        let shift = SIMD3<Int>(i & 1, (i >> 1) & 1, (i >> 2) & 1)
        var cell = base &+ shift
        for axis in 0..<3 { cell[axis] = max(0, min(dims[axis]-1, cell[axis])) }
        let offset = 4 * ((cell.z * dims.y + cell.y) * dims.x + cell.x)
        let wx = shift.x == 0 ? 1-t.x : t.x
        let wy = shift.y == 0 ? 1-t.y : t.y
        let wz = shift.z == 0 ? 1-t.z : t.z
        result += Float(field.xy[offset+1]) / 255 * wx * wy * wz
      }
      return result
    }
    var worst: Float = 0
    for step in 0..<55 {
      let index = first + step
      let p = params[2 + 2*index]
      let point = V3(p.x,p.y,p.z)
      let receiver = try XCTUnwrap(WorldPosition(meters: SIMD3<Double>(point)))
      let sample = try XCTUnwrap(sky.sample(at: receiver))
      let lit = try XCTUnwrap(sample.diffuseRadiance(normal: [-1,0,0]))
      let weight = values[index].y
      let actual = lit * (1 - weight + weight * values[index].x)
      let fraction = (p.x - outside + 1) / 2
      let blend = min(Float(1),max(0,(p.x - outside)/(textures.minimum.w + 0.28)))
      let fade = blend * blend * (3 - 2 * blend)
      let reference = (grey + (warm-grey)*fraction) * (1 - fade + fade * visibility(point))
      worst = max(worst,simd_reduce_max(abs(actual - reference)))
    }
    XCTAssertLessThanOrEqual(worst, 0.005)
    // Same nonzero sky at the opposing wall and opening lobes of the authored cell.
    let sunlit = try XCTUnwrap(b.diffuseRadiance(normal: [1,0,0]))
    XCTAssertGreaterThan(simd_length(sunlit), 0.5)
    XCTAssertEqual(expected[0], 0)
    let closed = sunlit * values[0].x
    XCTAssertGreaterThan(simd_length(sunlit * values[1].x), 0.1)
    XCTAssertLessThanOrEqual(simd_length(closed), 0.00001)
    print("Daylight threshold", 55, worst, simd_length(closed))
  }
}
