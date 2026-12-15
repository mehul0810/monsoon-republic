import Metal
import MonsoonAssets
import XCTest
import simd
@testable import MonsoonApplication

final class TeaReplayTests: XCTestCase {
  func testAllPourSamplesExcludeTheLowerBodyAndOppositeHand() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let poses = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension:"poses"))
    let count = mesh.vertices.count
    guard count > 1277, poses.count == 16 + count * 144 * 12 else {
      return XCTFail("Unexpected default cast layout")
    }
    let library = try QuarterShader.makeLibrary(device, extra:"""
      kernel void gripMask(device const float3 *bind [[buffer(0)]],
                           device const PackedPose *clip [[buffer(1)]],
                           device float *result [[buffer(2)]],
                           uint2 pixel [[thread_position_in_grid]],
                           constant uint &count [[buffer(3)]]) {
          uint i=pixel.x+pixel.y*count;
          result[i]=teaHandWeight(bind[pixel.x],float3(clip[i].pos)*.001);
      }
      """)
    let shader = try XCTUnwrap(library.makeFunction(name:"gripMask"))
    let pipeline = try device.makeComputePipelineState(function:shader)
    let command = try XCTUnwrap(device.makeCommandQueue()?.makeCommandBuffer())
    let bind = mesh.vertices.map { $0.position }
    let vertices = try XCTUnwrap(device.makeBuffer(bytes:bind,length:count*MemoryLayout<SIMD3<Float>>.stride))
    let start = 16 + 72 * count * 12
    let clip = try XCTUnwrap(poses.withUnsafeBytes {
      device.makeBuffer(bytes:$0.baseAddress!.advanced(by:start),length:count*12*12)
    })
    let result = try XCTUnwrap(device.makeBuffer(length:count*12*4,options:.storageModeShared))
    let enc = try XCTUnwrap(command.makeComputeCommandEncoder())
    enc.setComputePipelineState(pipeline)
    enc.setBuffer(vertices,offset:0,index:0)
    enc.setBuffer(clip,offset:0,index:1)
    enc.setBuffer(result,offset:0,index:2)
    var n = UInt32(count)
    enc.setBytes(&n,length:4,index:3)
    enc.dispatchThreads(.init(width:count,height:12,depth:1),threadsPerThreadgroup:.init(width:32,height:1,depth:1))
    enc.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    let weights = result.contents().bindMemory(to:Float.self,capacity:count*12)
    for sample in 0..<12 {
      for i in [440,316,269,252,330,331,334,339] { XCTAssertEqual(weights[sample*count+i],1) }
      for i in 0..<count {
        let j = sample*count+i
        let y = poses.withUnsafeBytes { $0.loadUnaligned(fromByteOffset:start+12*j+2,as:Int16.self) }
        if y < 1000 || bind[i].x >= 0 || bind[i].y < 0.68 { XCTAssertEqual(weights[j],0) }
      }
    }
  }

  func testStationaryHistoryResetsOnMissingCompletionResizeStallAndCut() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let history = try XCTUnwrap(TeaHistory(QuarterShader.makeLibrary(device)))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let vp = matrix_identity_float4x4
    func submit(_ time:Float, _ width:Int, _ paired:Bool, camera:simd_float4x4 = matrix_identity_float4x4) throws {
      let command = try XCTUnwrap(queue.makeCommandBuffer())
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:width,height:16,mipmapped:false)
      d.usage = .shaderRead
      d.storageMode = .shared
      let texture = try XCTUnwrap(device.makeTexture(descriptor:d))
      let pixels = [UInt16](repeating:0,count:width*16*4)
      texture.replace(region:MTLRegionMake2D(0,0,width,16),mipmapLevel:0,withBytes:pixels,bytesPerRow:width*8)
      let projection = history.prepare(camera:camera,time:time,width:width,height:16,command:command)
      XCTAssertEqual(projection != camera,paired)
      let output = history.resolve(texture,command:command)
      XCTAssertEqual(output !== texture,paired)
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
    }
    try submit(0,16,false)
    try submit(0.02,16,true)
    try submit(0.04,32,false)
    try submit(0.4,32,false)
    var cut = vp
    cut.columns.3.x = 1
    try submit(0.42,32,false,camera:cut)
    let abandoned = try XCTUnwrap(queue.makeCommandBuffer())
    _ = history.prepare(camera:cut,time:0.43,width:32,height:16,command:abandoned)
    try submit(0.44,32,false,camera:cut)
    try submit(0.46,32,true,camera:cut)
    try submit(0.48,1921,false)
  }
}
