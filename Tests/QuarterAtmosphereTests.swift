import AegisMetal
import Metal
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class QuarterAtmosphereTests: XCTestCase {
  func testRegionalFogRetainsClearContrastAndRespondsToStorm() throws {
    var weather = QuarterWeather()
    let clear = try XCTUnwrap(weather.atmosphere(dusk:0))
    let baseline = weather.regionalExtinction(clear)
    XCTAssertEqual(baseline,clear.extinctionPerMeter*0.52,accuracy:1e-7)
    weather.advance(60)
    let storm = try XCTUnwrap(weather.atmosphere(dusk:0))
    let dense = weather.regionalExtinction(storm)
    XCTAssertGreaterThan(dense,storm.extinctionPerMeter)
    XCTAssertLessThan(dense,weather.consequences.fogExtinctionPerMeter)
    XCTAssertGreaterThan(exp(-50*dense),0.65)
    weather.advance(115)
    XCTAssertEqual(weather.regionalExtinction(try XCTUnwrap(weather.atmosphere(dusk:1))),baseline,accuracy:1e-7)
  }

  func testShowerTimelineAndRecovery() throws {
    var session = QuarterSession(try DistrictLayout.loadQuarterFixture())
    var replay = QuarterWeather()
    var peak: Float = 0
    for tick in 0...1440 {
      let t = Float(tick) / 8
      func ramp(_ a: Float, _ b: Float) -> Float {
        let x = min(1, max(0, (t-a)/(b-a)))
        return x*x*(3-2*x)
      }
      let w = session.weather
      peak = max(peak, abs(w.rain - ramp(15,41)*(1-ramp(76,99))),
                 abs(w.wetness - ramp(18,58)*(1-ramp(97,174))))
      XCTAssertEqual(w.state, replay.state)
      if tick == 0 || tick == 1440 { XCTAssertEqual(session.phoneWeatherCode, 0) }
      if tick == 480 { XCTAssertEqual(session.phoneWeatherCode, 3) }
      if tick == 840 {
        XCTAssertEqual(w.rain, 0)
        XCTAssertGreaterThan(w.wetness, 0.9)
        XCTAssertEqual(session.phoneWeatherCode, 1)
      }
      session.weather.advance(.nan)
      session.weather.advance(.infinity)
      XCTAssertEqual(session.weather.state, w.state)
      session.weather.advance(0.125)
      replay.advance(0.0625)
      replay.advance(0.0625)
    }
    print("Shower peak", peak)
    XCTAssertLessThanOrEqual(peak, 0.002)
  }

  func testQuayJointPreservesCoverageAsTheCameraMoves() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let library = try QuarterShader.makeLibrary(device, extra: """
      kernel void quayCoverage(device float *out [[buffer(0)]], uint i [[thread_position_in_grid]]) {
        float span=i<16 ? .04 : .24;
        float offset=float(i%16)/16.;
        float sum=0.;
        for(int j=-2;j<=2;++j)
          sum+=quayStripCoverage(abs(float(j)-offset)*span,.012,span);
        out[i]=sum*span;
      }
      """)
    let fn = try XCTUnwrap(library.makeFunction(name:"quayCoverage"))
    let pipeline = try device.makeComputePipelineState(function:fn)
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let output = try XCTUnwrap(device.makeBuffer(length:32*MemoryLayout<Float>.stride,options:.storageModeShared))
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(output,offset:0,index:0)
    encoder.dispatchThreads(.init(width:32,height:1,depth:1),threadsPerThreadgroup:.init(width:16,height:1,depth:1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    let measured = output.contents().bindMemory(to:Float.self,capacity:32)
    for i in 0..<32 { XCTAssertEqual(measured[i],0.024,accuracy:0.00001,"sample \(i)") }
  }

  func testAirAndStripAgainstReferences() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let library = try QuarterShader.makeLibrary(device, extra: """
      kernel void airStripProbe(constant Uniforms &u [[buffer(0)]],
                          device float4 *out [[buffer(1)]], uint i [[thread_position_in_grid]]) {
        constexpr float metres[] = {0,10,100,500};
        out[i]=float4(quarterAerialPerspective(float3(.7),float3(metres[i],0,0),u),1);
        // Dense uniform spatial integration instead of the production angular quadrature.
        float3 n=float3(0,1,0), v=normalize(float3(.2*float(i),1,.1));
        float3 center=float3(.2,1.8,.25), axis=float3(0,0,.789);
        for (uint m=0;m<2;++m) {
          float3 base=float3(.42,.34,.22);
          float3 actual=aegis::strip_direct(base,float(m),.6,.04,n,v,center,axis,-n,.017);
          float3 ref=0;
          for(uint j=0;j<1024;++j) {
            float3 ray=center+axis*((float(j)+.5)/512.-1.);
            float len=length(ray);
            ref+=aegis::diffuser_direct(base,float(m),.6,.04,n,v,ray/len,.017/len)
                 *(ray.y/len)/(len*len+.017*.017);
          }
          out[4+8*m+i]=float4(actual,1);
          out[8+8*m+i]=float4(ref/1024.,1);
        }
        out[20+i]=float4(aegis::strip_direct(float3(.5),0,.6,.04,n,v,center,float3(0),-n,.017),1);
      }
      """)
    // Aerial perspective shares the regional material specialization.
    // Probe the full reference path rather than passing an unspecialized
    // function to Metal (which the validator rejects before dispatch).
    let constants = MTLFunctionConstantValues()
    var ordinary = false
    constants.setConstantValue(&ordinary, type: .bool, index: 5)
    let function = try library.makeFunction(name: "airStripProbe", constantValues: constants)
    let pipeline = try device.makeComputePipelineState(function: function)
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let output = try XCTUnwrap(device.makeBuffer(length: 24*16, options: .storageModeShared))
    var weather = QuarterWeather()
    for dt: Float in [0,60,45] {
      weather.advance(dt)
      XCTAssertNil(weather.atmosphere(dusk: 0, exposure: .nan))
      let air = try XCTUnwrap(weather.atmosphere(dusk: 0))
      XCTAssertEqual(air.extinctionPerMeter, dt == 60 ? 0.0048 : 0.0033, accuracy: 1e-7)
      XCTAssertEqual(air.wetness, weather.wetness)
      for regional in [false,true] {
        var u = PlayUniform()
        u.lowlandAir = SIMD4(air.linearHazeColor,air.extinctionPerMeter)
        if regional {
          u.quality.y = 1
          u.lowlandAir.w = weather.regionalExtinction(air)
        }
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        encoder.setBytes(&u,length:MemoryLayout<PlayUniform>.stride,index:0)
        encoder.setBuffer(output,offset:0,index:1)
        encoder.dispatchThreads(.init(width:4,height:1,depth:1),threadsPerThreadgroup:.init(width:4,height:1,depth:1))
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status,.completed)
        let p = output.contents().bindMemory(to:SIMD4<Float>.self,capacity:24)
        var hazeError: Float = 0, stripRelative: Float = 0
        for (i,metres) in [Float(0),10,100,500].enumerated() {
          let reference = try XCTUnwrap(air.transmittance(distanceMeters: metres))
          let t = regional ? exp(-metres*weather.regionalExtinction(air)) : reference
          for c in 0..<3 {
            let expected = 0.7*t + air.linearHazeColor[c]*(1-t)
            XCTAssertEqual(p[i][c], expected, accuracy: 0.0005)
            hazeError = max(hazeError,abs(p[i][c]-expected))
            XCTAssertEqual(p[20+i][c],0)
            for start in [4,12] {
              let ref = p[start+4+i][c]
              XCTAssertGreaterThan(ref,0)
              XCTAssertEqual(p[start+i][c],ref,accuracy:max(0.001,0.03*ref))
              stripRelative = max(stripRelative,abs(p[start+i][c]-ref)/ref)
            }
          }
        }
        print("Air and strip",dt,regional,hazeError,stripRelative)
      }
    }
  }

  func testSDRResolveRecoversAfterWrongAttachment() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let resolve = try ToneMapPass(device: device)
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    func target(_ format: MTLPixelFormat) throws -> any MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:1,height:1,mipmapped:false)
      d.storageMode = .shared
      d.usage = [.renderTarget,.shaderRead]
      return try XCTUnwrap(device.makeTexture(descriptor:d))
    }
    let source = try target(.rgba16Float), output = try target(.bgra8Unorm_srgb)
    var rgb = SIMD4<Float16>(4,1,0,1)
    let pixel = MTLRegionMake2D(0,0,1,1)
    source.replace(region:pixel,mipmapLevel:0,withBytes:&rgb,bytesPerRow:8)
    XCTAssertFalse(resolve.encode(source:source,output:try target(.bgra8Unorm),command:command))
    XCTAssertTrue(resolve.encode(source:source,output:output,command:command))
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    var bgra = SIMD4<UInt8>.zero
    output.getBytes(&bgra,bytesPerRow:4,from:pixel,mipmapLevel:0)
    print("SDR resolve", bgra)
    for i in 0..<4 { XCTAssertEqual(Int(bgra[i]),[0,188,231,255][i],accuracy:1) }
  }
}
