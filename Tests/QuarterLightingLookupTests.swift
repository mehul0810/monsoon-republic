import AegisMetal
import simd
import Metal
import MonsoonAssets
@testable import MonsoonApplication
import XCTest

final class QuarterLightingLookupTests: XCTestCase {
  func testDistrictSoilRespondsToRainAndFiltersDistantPlots() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let library = try QuarterShader.makeLibrary(device,extra:"""
      kernel void sampleSoil(device float4 *out [[buffer(0)]],uint id [[thread_position_in_grid]]) {
          float2 sites[7]={float2(721.,-1251.),float2(1881.,376.),float2(-405.,-1490.),
                           float2(-405.,-1490.),float2(0.),float2(-405.,-1490.),float2(1184.,248.)};
          float3 base=float3(.4);
          float rough=.9;
          districtSoil(base,rough,sites[id/2],id/2==5 ? .64 : 1.,id/2==3 ? 25. : .03,float(id%2));
          out[id]=float4(base,rough);
      }
      """)
    let pipeline = try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"sampleSoil")))
    let data = try XCTUnwrap(device.makeBuffer(length:14*MemoryLayout<V4>.stride,options:.storageModeShared))
    let command = try XCTUnwrap(device.makeCommandQueue()?.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(data,offset:0,index:0)
    encoder.dispatchThreads(MTLSize(width:14,height:1,depth:1),threadsPerThreadgroup:MTLSize(width:14,height:1,depth:1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    let samples = data.contents().bindMemory(to:V4.self,capacity:14)
    for i in [0,2,4,12] {
      XCTAssertLessThan(samples[i+1].x,samples[i].x)
      XCTAssertLessThan(samples[i+1].w,samples[i].w)
    }
    for i in 6..<12 { XCTAssertEqual(samples[i],V4(0.4,0.4,0.4,0.9)) }
  }

  func testWashReadsBothTrackBuffersAndInterpolatesAroundTheTurn() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let library = try QuarterShader.makeLibrary(device,extra:"""
      kernel void sampleWash(device float4 *out [[buffer(0)]],constant Uniforms &u [[buffer(1)]]) {
          out[0]=float4(sternWash(float2(0.,1.),u.washNear,u.washFar),1.);
          out[1]=float4(sternWash(float2(3.,-3.),u.washNear,u.washFar),1.);
          out[2]=float4(sternWash(float2(5.,-7.),u.washNear,u.washFar),1.);
          out[3]=float4(sternWash(float2(0.),float4x4(0.),float4x4(0.)),1.);
      }
      """)
    var u = PlayUniform()
    u.washNear = simd_float4x4(columns:([0,0,0,4],[1,0,1,4],[2,0,2,4],[3,0,3,4]))
    u.washFar = simd_float4x4(columns:([3,-2,4,4],[3,-4,6,3],[3,-6,8,2],[3,-9,11,0]))
    let pipeline = try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"sampleWash")))
    let data = try XCTUnwrap(device.makeBuffer(length:4*MemoryLayout<V4>.stride,options:.storageModeShared))
    let command = try XCTUnwrap(device.makeCommandQueue()?.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(data,offset:0,index:0)
    encoder.setBytes(&u,length:MemoryLayout<PlayUniform>.stride,index:1)
    let one = MTLSize(width:1,height:1,depth:1)
    encoder.dispatchThreads(one,threadsPerThreadgroup:one)
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    let hit = data.contents().assumingMemoryBound(to:V4.self)
    XCTAssertEqual(hit[0],[1,0,4,1])
    XCTAssertEqual(hit[1],[0,5,3.5,1])
    XCTAssertEqual(hit[2].x,2,accuracy:0.0001)
    XCTAssertEqual(hit[2].y,9,accuracy:0.0001)
    XCTAssertEqual(hit[2].z,Float(4)/3,accuracy:0.0001)
    XCTAssertEqual(hit[3],[0,0,0,1])
  }

  func testFabricFootprintPreservesMagnificationAndBoundsAnisotropy() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let library = try QuarterShader.makeLibrary(device,extra:"""
      kernel void probeFabric(device float4 *result [[buffer(0)]],uint i [[thread_position_in_grid]]) {
          float2 a=float2(16.,0.)/512., b=float2(0.,2.)/512.;
          FabricFootprint f=fabricFootprint(a,b,512.);
          if(i==0) f=fabricFootprint(float2(0.),float2(0.),512.);
          if(i==1) f=fabricFootprint(a*.25,b*2.,512.);
          if(i==3) f=fabricFootprint(b,-a,512.);
          if(i==4) f=fabricFootprint(a.yx,b.yx,512.);
          result[i]=float4(f.axis*512.,f.mip,0.);
      }
      """)
    let pipeline = try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"probeFabric")))
    let data = try XCTUnwrap(device.makeBuffer(length:5*MemoryLayout<SIMD4<Float>>.stride,options:.storageModeShared))
    let command = try XCTUnwrap(device.makeCommandQueue()?.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(data,offset:0,index:0)
    encoder.dispatchThreads(.init(width:5,height:1,depth:1),threadsPerThreadgroup:.init(width:5,height:1,depth:1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    let samples = data.contents().assumingMemoryBound(to:SIMD4<Float>.self)
    XCTAssertEqual(samples[0],.zero)
    XCTAssertEqual(samples[1],[0,0,2,0])
    XCTAssertEqual(samples[2],samples[3])
    XCTAssertEqual(samples[2].x,sqrt(Float(240)),accuracy:0.001)
    XCTAssertEqual(samples[2].y,0)
    XCTAssertEqual(samples[2].z,2,accuracy:0.001)
    XCTAssertEqual(samples[4].y,samples[2].x,accuracy:0.001)
    XCTAssertEqual(samples[4].x,0)
  }

  func testWeatherUpdatesStayBoundToTheirOwnSky() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let peaks = try QuarterMotionQA.verifyWeatherUpdates(queue:XCTUnwrap(device.makeCommandQueue()))
    XCTAssertEqual(peaks.count,4)
    XCTAssertTrue(peaks.allSatisfy { $0.isFinite && $0 <= 0.002 })
  }

  func testPackedShadowMatchesNineHardwareComparisons() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let library = try QuarterShader.makeLibrary(device, extra:"""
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
    let library = try QuarterShader.makeLibrary(device, extra:"""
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
    let kernel = try XCTUnwrap(library.makeFunction(name:"quarterReflectedSky"))
    let bake = try HDRLightingLookupPass(queue:queue,kernel:kernel,width:512,height:128,
                                         maximumTextureBytes:512 * 1024)
    let sample = try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"lookupTestSky")))
    let count = 113*80
    let errors = try XCTUnwrap(device.makeBuffer(length:count*MemoryLayout<Float>.stride,options:.storageModeShared))
    for (cover,dusk,elapsed): (Float,Float,Float) in [(0,0,0), (1,0.65,41), (0.5,0,173)] {
      var state = PlayUniform()
      state.weather = [cover,0,0,elapsed]
      state.sunlight.w = dusk
      let command = try XCTUnwrap(queue.makeCommandBuffer())
      let sky = try XCTUnwrap(bake.encode(parameters:[cover,dusk,elapsed,0],command:command))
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

  private func values(_ buffer: any MTLBuffer,_ count: Int) -> UnsafeBufferPointer<Float> {
    UnsafeBufferPointer(start:buffer.contents().assumingMemoryBound(to:Float.self),count:count)
  }
}
