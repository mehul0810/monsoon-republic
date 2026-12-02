import AegisCore
import Metal
import MonsoonAssets
@testable import MonsoonApplication
import XCTest
import simd

final class KavyaSkeletalRenderingTests: XCTestCase {
  func testVertexPathUsesFourJointPaletteWeights() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let source = try String(contentsOf: DistrictDecoration.quarterResource("Quarter", extension: "metal"), encoding: .utf8)
    let probe = """
    kernel void skeletalProbe(device const Vtx *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]],
      device const PackedPose *poses [[buffer(2)]], constant FootFit &fit [[buffer(3)]],
      device const uchar *weights [[buffer(4)]], constant PlayerJointUniform &joints [[buffer(5)]],
      device const float4 *greeting [[buffer(6)]], device const float4 *phone [[buffer(7)]],
      device const SkeletalInfluence *skin [[buffer(8)]], constant float4x4 *palette [[buffer(9)]],
      device float4 *out [[buffer(10)]]) {
      out[0] = float4(placed(0,v,u,poses,fit,weights,joints,greeting,phone,skin,palette,poses,poses,poses,poses,poses).world,1);
    }
    """
    let library = try device.makeLibrary(source: source + "\n" + probe, options: nil)
    let pipeline = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "skeletalProbe")))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let input = [QuarterVertex([1,2,3],[0,1,0],[0,0],[1,1,1])]
    let vertex = try input.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)) }
    let influences = [KavyaSkeletalPlayer.Influence(joints: [0,1,2,3], weights: [0.1,0.2,0.3,0.4])]
    let skin = try influences.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)) }
    var matrices = Array(repeating: matrix_identity_float4x4, count: 4)
    for i in matrices.indices { matrices[i].columns.3.x = Float(i) }
    let output = try XCTUnwrap(device.makeBuffer(length: MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared))
    let dummy = try XCTUnwrap(device.makeBuffer(length: 512, options: .storageModeShared))
    var uniforms = PlayUniform()
    uniforms.skeletal.x = 1
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(vertex, offset: 0, index: 0)
    encoder.setBytes(&uniforms, length: MemoryLayout<PlayUniform>.stride, index: 1)
    for index in 2...7 { encoder.setBuffer(dummy, offset: 0, index: index) }
    encoder.setBuffer(skin, offset: 0, index: 8)
    matrices.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 9) }
    encoder.setBuffer(output, offset: 0, index: 10)
    encoder.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status, .completed)
    let result = output.contents().load(as: SIMD4<Float>.self)
    XCTAssertEqual(result.x, 3, accuracy: 0.0001)
    XCTAssertEqual(result.y, 2, accuracy: 0.0001)
    XCTAssertEqual(result.z, 3, accuracy: 0.0001)
  }
}
