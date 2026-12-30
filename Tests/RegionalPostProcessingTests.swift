import AegisCore
import AegisMetal
import Metal
import XCTest
@testable import MonsoonApplication

final class RegionalPostProcessingTests: XCTestCase {
  func testRoomExposureAdaptsWithoutAFlashAndReturnsOutside() {
    var state=RegionalExposure()
    XCTAssertEqual(state.stops,-0.12,accuracy:0.0001)
    state.update(enclosed:true,cloud:0,dusk:0,dt:0.5)
    XCTAssertLessThanOrEqual(state.stops,-0.12+0.085+0.0001)
    for _ in 0..<120 { state.update(enclosed:true,cloud:0,dusk:0,dt:1/60) }
    XCTAssertEqual(state.stops,0.71,accuracy:0.0001)
    state.update(enclosed:false,cloud:0,dusk:0,dt:0.5)
    XCTAssertGreaterThanOrEqual(state.stops,0.71-0.24-0.0001)
    for _ in 0..<60 { state.update(enclosed:false,cloud:0,dusk:0,dt:1/60) }
    XCTAssertEqual(state.stops,-0.12,accuracy:0.0001)
    for _ in 0..<120 { state.update(enclosed:false,cloud:1,dusk:1,dt:1/60) }
    XCTAssertEqual(state.stops,0.26,accuracy:0.0001)
  }

  func testFrameBudgetRequiresHeadroomAndUsesFasterHDTarget() {
    XCTAssertEqual(RegionalResolution.preferredFPS(width:1920,height:1080),60)
    XCTAssertEqual(RegionalResolution.preferredFPS(width:3840,height:2160),30)
    var policy=RegionalBloomBudget()
    for _ in 0..<23 {policy.update(gpuMS:16,targetFPS:30,detail:.full,nominal:true)}
    XCTAssertFalse(policy.enabled)
    policy.update(gpuMS:16,targetFPS:30,detail:.full,nominal:true)
    XCTAssertTrue(policy.enabled)
    policy.update(gpuMS:31,targetFPS:30,detail:.full,nominal:true)
    XCTAssertFalse(policy.enabled)
    for _ in 0..<90 {policy.update(gpuMS:10,targetFPS:30,detail:.full,nominal:true)}
    XCTAssertFalse(policy.enabled)
    for _ in 0..<24 {policy.update(gpuMS:10,targetFPS:30,detail:.full,nominal:true)}
    XCTAssertTrue(policy.enabled)
    policy.update(gpuMS:8,targetFPS:30,detail:.balanced,nominal:true)
    XCTAssertFalse(policy.enabled)
    policy.update(gpuMS:6,targetFPS:60,detail:.full,nominal:false)
    XCTAssertFalse(policy.enabled)
  }

  func testBoundedHardwareAdaptivePolicy() {
    XCTAssertTrue(RegionalPostProcessing.eligible(width:3840,height:2160,detail:.full))
    XCTAssertTrue(RegionalPostProcessing.eligible(width:1920,height:1080,detail:.full))
    XCTAssertFalse(RegionalPostProcessing.eligible(width:3840,height:2160,detail:.balanced))
    XCTAssertFalse(RegionalPostProcessing.eligible(width:1920,height:1080,detail:.constrained))
    XCTAssertFalse(RegionalPostProcessing.eligible(width:8192,height:4320,detail:.full))
    XCTAssertFalse(RegionalPostProcessing.eligible(width:0,height:2160,detail:.full))
    XCTAssertFalse(RegionalPostProcessing.eligible(width:1,height:0,detail:.full))
  }

  func testSpatialHDReservesBloomStartupWithoutChangingNativeOrThirtyFPS() {
    var hd = RegionalBloomBudget(), native = hd, large = hd
    for _ in 0..<90 {
      hd.update(gpuMS:10,targetFPS:60,detail:.full,nominal:true,spatial:true)
      native.update(gpuMS:10,targetFPS:60,detail:.full,nominal:true)
      large.update(gpuMS:16,targetFPS:30,detail:.full,nominal:true,spatial:true)
    }
    XCTAssertFalse(hd.enabled)
    XCTAssertTrue(native.enabled && large.enabled)
    for _ in 0..<23 { hd.update(gpuMS:5,targetFPS:60,detail:.full,nominal:true,spatial:true) }
    XCTAssertFalse(hd.enabled)
    hd.update(gpuMS:5,targetFPS:60,detail:.full,nominal:true,spatial:true)
    XCTAssertTrue(hd.enabled)
    hd.update(gpuMS:12,targetFPS:60,detail:.full,nominal:true,spatial:true)
    XCTAssertTrue(hd.enabled)
    hd.update(gpuMS:15,targetFPS:60,detail:.full,nominal:true,spatial:true)
    XCTAssertFalse(hd.enabled)
  }

  func testOddDrawableUsesEngineHalfSizes() throws {
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let post = try RegionalPostProcessing(device:device)
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:ToneMapPass.sceneFormat,
      width:17,height:15,mipmapped:false)
    d.storageMode = .shared
    d.usage = .shaderRead
    let source = try XCTUnwrap(device.makeTexture(descriptor:d))
    [UInt16](repeating:0,count:17*15*4).withUnsafeBytes {
      source.replace(region:MTLRegionMake2D(0,0,17,15),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:17*8)
    }
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    XCTAssertFalse(post.apply(source,detail:.full,command:command) === source)
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
  }

  func testActualEngineBloomSpreadsHighlightsAndQualityFallbackPreservesHDR() throws {
    let device=try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let queue=try XCTUnwrap(device.makeCommandQueue())
    let post=try RegionalPostProcessing(device:device)
    let d=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:ToneMapPass.sceneFormat,
      width:16,height:16,mipmapped:false)
    d.storageMode = .shared; d.usage = [.shaderRead,.shaderWrite]
    let source=try XCTUnwrap(device.makeTexture(descriptor:d))
    let copy=try XCTUnwrap(device.makeTexture(descriptor:d))
    var pixels=[Float16](repeating:0,count:16*16*4)
    for pixel in 0..<256 { pixels[pixel*4+3]=1 }
    // A two-by-two emitter exceeds the bounded knee; other pixels are black.
    for y in 6...7 { for x in 6...7 {
      let i=(y*16+x)*4;pixels[i]=5;pixels[i+1]=3;pixels[i+2]=1
    }}
    pixels.withUnsafeBytes {
      source.replace(region:MTLRegionMake2D(0,0,16,16),mipmapLevel:0,
        withBytes:$0.baseAddress!,bytesPerRow:16*8)
    }
    let command=try XCTUnwrap(queue.makeCommandBuffer())
    XCTAssertTrue(post.apply(source,detail:.balanced,command:command) === source)
    XCTAssertFalse(post.applied)
    let result=post.apply(source,detail:.full,command:command)
    XCTAssertTrue(post.applied)
    XCTAssertFalse(result === source)
    let blit=try XCTUnwrap(command.makeBlitCommandEncoder())
    blit.copy(from:result,sourceSlice:0,sourceLevel:0,sourceOrigin:.init(x:0,y:0,z:0),
              sourceSize:.init(width:16,height:16,depth:1),to:copy,destinationSlice:0,
              destinationLevel:0,destinationOrigin:.init(x:0,y:0,z:0))
    blit.endEncoding();command.commit();command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    var actual=[Float16](repeating:0,count:16*16*4)
    actual.withUnsafeMutableBytes {
      copy.getBytes($0.baseAddress!,bytesPerRow:16*8,
                    from:MTLRegionMake2D(0,0,16,16),mipmapLevel:0)
    }
    XCTAssertTrue(actual.allSatisfy{$0.isFinite})
    XCTAssertGreaterThan(actual[(6*16+8)*4],0)
    XCTAssertGreaterThan(actual[(6*16+6)*4],5)
    XCTAssertLessThan(actual[(6*16+6)*4],6)
  }
}
