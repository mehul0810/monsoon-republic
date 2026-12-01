import Metal
import MonsoonAssets
@testable import MonsoonApplication
import XCTest

final class QuarterLightingLookupTests: XCTestCase {
  func testPackedShadowMatchesNineHardwareComparisons() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let library = try makeLibrary(device,extra:"""
      struct LookupDepth { float z [[depth(any)]]; };
      fragment LookupDepth lookupTestDepth(float4 p [[position]]) {
          uint2 xy=uint2(p.xy);
          return LookupDepth{float((xy.x*13u+xy.y*7u+xy.x*xy.y)%29u+1u)/31.};
      }
      kernel void lookupTestShadow(depth2d<float> map [[texture(0)]],
                                   device float2 *result [[buffer(0)]],uint id [[thread_position_in_grid]]) {
          constexpr sampler cmp(coord::normalized,address::clamp_to_edge,filter::linear,compare_func::less_equal);
          float2 uv=float2(id%83u,id/83u)/float2(82.,60.);
          float reference=float(id%127u+1u)/129.;
          float original=0.;
          for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++)
            original+=map.sample_compare(cmp,uv+float2(x,y)/16.,reference)/9.;
          result[id]=float2(original,abs(original-quarterShadowVisibility(map,uv,reference)));
      }
      """)
    let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float,width:16,height:16,mipmapped:false)
    texture.storageMode = .private
    texture.usage = [.renderTarget,.shaderRead]
    let depth = try XCTUnwrap(device.makeTexture(descriptor:texture))
    let pipeline = MTLRenderPipelineDescriptor()
    pipeline.vertexFunction = try XCTUnwrap(library.makeFunction(name:"quarterSky"))
    pipeline.fragmentFunction = try XCTUnwrap(library.makeFunction(name:"lookupTestDepth"))
    pipeline.depthAttachmentPixelFormat = .depth32Float
    let state = MTLDepthStencilDescriptor()
    state.isDepthWriteEnabled = true
    let pass = MTLRenderPassDescriptor()
    pass.depthAttachment.texture = depth
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.storeAction = .store
    pass.depthAttachment.clearDepth = 1
    let render = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor:pass))
    render.setRenderPipelineState(try device.makeRenderPipelineState(descriptor:pipeline))
    render.setDepthStencilState(try XCTUnwrap(device.makeDepthStencilState(descriptor:state)))
    render.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
    render.endEncoding()
    let count = 83*61
    let buffer = try XCTUnwrap(device.makeBuffer(length:count*MemoryLayout<SIMD2<Float>>.stride,options:.storageModeShared))
    let compare = try XCTUnwrap(command.makeComputeCommandEncoder())
    compare.setComputePipelineState(try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"lookupTestShadow"))))
    compare.setTexture(depth,index:0)
    compare.setBuffer(buffer,offset:0,index:0)
    compare.dispatchThreads(.init(width:count,height:1,depth:1),threadsPerThreadgroup:.init(width:32,height:1,depth:1))
    compare.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    let measured = UnsafeBufferPointer(start:buffer.contents().assumingMemoryBound(to:SIMD2<Float>.self),count:count)
    XCTAssertTrue(measured.contains { $0.x > 0.3 && $0.x < 0.7 })
    XCTAssertTrue(measured.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    XCTAssertLessThan(try XCTUnwrap(measured.map(\.y).max()),0.006)
  }

  func testWeatherLookupMatchesTheAnalyticSkyAcrossTheAzimuthSeam() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let library = try makeLibrary(device,extra:"""
      kernel void lookupTestSky(texture2d<half> sky [[texture(0)]],constant Uniforms &u [[buffer(1)]],
                                device float *error [[buffer(0)]],uint id [[thread_position_in_grid]]) {
          float a=(float(id%113u)/112.-.5)*skyTau;
          uint row=id/113u;
          float y=row<64u ? mix(-.05,.96,float(row)/63.) : mix(.97,1.,float(row-64u)/15.);
          float r=sqrt(max(0.,1.-y*y));
          float3 dir=float3(cos(a)*r,y,sin(a)*r);
          float3 delta=abs(reflectedSky(sky,dir)-weatherSky(dir,u.weather,u.sunlight.w));
          error[id]=max(delta.x,max(delta.y,delta.z))*smoothstep(-.05,.33,y);
      }
      """)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:512,height:128,mipmapped:false)
    descriptor.usage = [.shaderRead,.shaderWrite]
    descriptor.storageMode = .private
    let sky = try XCTUnwrap(device.makeTexture(descriptor:descriptor))
    let bake = try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"quarterReflectedSky")))
    let sample = try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"lookupTestSky")))
    let count = 113*80
    let errors = try XCTUnwrap(device.makeBuffer(length:count*MemoryLayout<Float>.stride,options:.storageModeShared))
    for (cover,dusk,elapsed): (Float,Float,Float) in [(0,0,0), (1,0.65,41), (0.5,0,173)] {
      var state = PlayUniform()
      state.weather = [cover,0,0,elapsed]
      state.sunlight.w = dusk
      let command = try XCTUnwrap(queue.makeCommandBuffer())
      let encode = try XCTUnwrap(command.makeComputeCommandEncoder())
      encode.setComputePipelineState(bake)
      encode.setTexture(sky,index:0)
      encode.setBytes(&state,length:MemoryLayout<PlayUniform>.stride,index:1)
      encode.dispatchThreads(.init(width:sky.width,height:sky.height,depth:1),
                             threadsPerThreadgroup:.init(width:16,height:8,depth:1))
      encode.endEncoding()
      let verify = try XCTUnwrap(command.makeComputeCommandEncoder())
      verify.setComputePipelineState(sample)
      verify.setTexture(sky,index:0)
      verify.setBuffer(errors,offset:0,index:0)
      verify.setBytes(&state,length:MemoryLayout<PlayUniform>.stride,index:1)
      verify.dispatchThreads(.init(width:count,height:1,depth:1),threadsPerThreadgroup:.init(width:32,height:1,depth:1))
      verify.endEncoding()
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      let error = values(errors,count)
      XCTAssertTrue(error.allSatisfy(\.isFinite))
      XCTAssertLessThan(try XCTUnwrap(error.max()),0.025)
      XCTAssertLessThan(error.reduce(0,+)/Float(count),0.002)
    }
  }

  private func makeLibrary(_ device: any MTLDevice, extra: String) throws -> any MTLLibrary {
    let url = try DistrictDecoration.quarterResource("Quarter",extension:"metal")
    return try device.makeLibrary(source:String(contentsOf:url,encoding:.utf8)+"\n"+extra,options:nil)
  }

  private func values(_ buffer: any MTLBuffer,_ count: Int) -> UnsafeBufferPointer<Float> {
    UnsafeBufferPointer(start:buffer.contents().assumingMemoryBound(to:Float.self),count:count)
  }
}
