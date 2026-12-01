import AegisCore
import Metal
import MonsoonAssets
import XCTest
import simd

final class QuarterGaitSamplingTests: XCTestCase {
  func testMetalGaitArcsAgreeWithCPUAndEaseThroughKeyPoses() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let url = try DistrictDecoration.quarterResource("Quarter", extension: "metal")
    let probe = """
    kernel void probeGait(device const PackedPose *poses [[buffer(0)]],
                          device const uint4 *queries [[buffer(1)]],
                          device float4 *result [[buffer(2)]], uint i [[thread_position_in_grid]]) {
        uint4 q = queries[i];
        float3x2 v = poseSample(poses, q.y, int(q.x), int(q.z), as_type<float>(q.w), true);
        result[i] = float4(v[0].x, v[1].x, v[2].x, 1.);
    }
    """
    let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8) + "\n" + probe, options: nil)
    let pipeline = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "probeGait")))
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let count = mesh.vertices.count
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    guard data.count == 16 + 12 * 12 * count * 12 else { return XCTFail("Unexpected pose stream length") }
    // Sample the original mesh near a hand, a knee and a shoe at every gait key,
    // including the wrap from the last key into the next stride.
    let targets: [SIMD3<Float>] = [[0.31, 0.81, 0], [0.13, 0.48, 0], [-0.14, 0.03, 0.08]]
    let vertices = try targets.map { target in
      try XCTUnwrap(mesh.vertices.indices.min {
        simd_distance_squared(mesh.vertices[$0].position, target) < simd_distance_squared(mesh.vertices[$1].position, target)
      })
    }
    var queries: [SIMD4<UInt32>] = []
    var expected: [SIMD3<Float>] = []
    var linearJump: Float = 0
    let epsilon: Float = 1 / 128
    for clip in [1, 10, 2, 4] {
      for vertex in vertices {
        func key(_ frame: Int) -> SIMD3<Float> {
          let pos = 16 + ((clip * 12 + (frame + 12) % 12) * count + vertex) * 12
          return data.withUnsafeBytes { bytes in
            func axis(_ lane: Int) -> Float {
              Float(bytes.loadUnaligned(fromByteOffset: pos + lane * 2, as: Int16.self)) * 0.001
            }
            return [axis(0), axis(1), axis(2)]
          }
        }
        for frame in 0..<12 {
          linearJump += simd_length(key(frame + 1) - 2 * key(frame) + key(frame - 1))
          for offset in [-epsilon, 0, epsilon, 0.5] {
            let cycle = (Float(frame) + offset) / 12
            let phase = (cycle - floor(cycle)) * 12
            let k = Int(phase)
            expected.append(try XCTUnwrap(MonotoneCubic.sample(previous: key(k - 1), start: key(k),
              end: key(k + 1), next: key(k + 2), progress: phase - Float(k))))
            queries.append([UInt32(count), UInt32(vertex), UInt32(clip), cycle.bitPattern])
          }
        }
      }
    }
    let poses = try data.withUnsafeBytes { bytes in
      try XCTUnwrap(device.makeBuffer(bytes: bytes.baseAddress! + 16, length: data.count - 16))
    }
    let input = try queries.withUnsafeBytes { bytes in
      try XCTUnwrap(device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count))
    }
    let output = try XCTUnwrap(device.makeBuffer(length: queries.count * MemoryLayout<SIMD4<Float>>.stride,
                                                  options: .storageModeShared))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    for (i, buffer) in [poses, input, output].enumerated() { encoder.setBuffer(buffer, offset: 0, index: i) }
    encoder.dispatchThreads(MTLSize(width: queries.count, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status, .completed)
    let results = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: queries.count)
    func position(_ i: Int) -> SIMD3<Float> {
      let p = results[i]
      return [p.x, p.y, p.z]
    }
    for i in expected.indices { XCTAssertLessThan(simd_distance(position(i), expected[i]), 0.00001) }
    var curvedJump: Float = 0
    for i in stride(from: 0, to: queries.count, by: 4) {
      curvedJump += simd_length(position(i + 2) - 2 * position(i + 1) + position(i)) / epsilon
    }
    XCTAssertGreaterThan(linearJump, 0.1)
    XCTAssertLessThan(curvedJump, linearJump * 0.10)
  }
}
