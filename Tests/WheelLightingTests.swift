import AegisCore
import Metal
import XCTest
import simd
@testable import MonsoonApplication

final class WheelLightingTests: XCTestCase {
  func testContactFramesMatchTheVisibleCommutersAndStayBounded() {
    let life = AvenueLife(regional:true)
    var framesSeen = 0
    for actor in life.cars {
      let eye = actor.position + [0.31,-1.78]
      let selected = life.contactFrames(from:eye,eye:eye)
      let nearby = life.cars.filter {
        life.visible($0,from:eye) && simd_distance_squared($0.position,eye)<36*36
      }.sorted { simd_distance_squared($0.position,eye)<simd_distance_squared($1.position,eye) }
      for i in 0..<4 {
        if i < nearby.count {
          let car = nearby[i]
          XCTAssertEqual(selected[i],V4(car.position.x,car.position.y,car.forward.x,car.forward.y))
          framesSeen += 1
        } else { XCTAssertEqual(selected[i],.zero) }
      }
    }
    XCTAssertGreaterThanOrEqual(framesSeen,8)
    let none = life.contactFrames(from:[2100,330],eye:[2100,330])
    for i in 0..<4 { XCTAssertEqual(none[i],.zero) }
    XCTAssertLessThanOrEqual(MemoryLayout<PlayUniform>.stride,4096)
  }

  func testSlopedDeckTyreContactHeadlightsAndWetBrakeReturn() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let library = try QuarterShader.makeLibrary(device,extra:"""
      kernel void wheelLightProbe(constant Uniforms &u [[buffer(0)]], device float4 *r [[buffer(1)]]) {
          float4 car=u.commuterFrames[3];
          float2 tyre=wheelFrame(car.xy,car.zw);
          r[0]=float4(tyre,axleHeight(tyre,u.wheelPlane),hatchOcclusion(tyre));
          r[1]=float4(hatchOcclusion(float2(0)),hatchOcclusion(float2(2.,0.)),
                      dippedLamp(float2(.61,8.),0.,1.,0.).x,dippedLamp(float2(5.,8.),0.,1.,0.).x);
          r[2]=float4(dippedLamp(float2(.61,-5.),0.,1.,0.).x,dippedLamp(float2(.61,8.),1.4,1.,0.).x,
                      dippedLamp(float2(.61,8.),0.,0.,1.).x,dippedLamp(float2(.61,8.),0.,0.,0.).x);
          r[3]=float4(wakeFilm(float2(.67,-2.5),1.,0.,1.,0.),wakeFilm(float2(.67,-2.5),0.,0.,1.,0.),
                      wakeFilm(float2(.67,2.5),1.,0.,1.,0.),wakeFilm(float2(2.,-2.5),1.,0.,1.,0.));
          float3 sky=normalize(float3(.73,.22,-.51));
          float4 shower=float4(.95,.92,.8,0.);
          r[4]=float4(weatherSky(sky,shower,.39,true),1.);
          shower.w=180.;
          r[5]=float4(weatherSky(sky,shower,.39,true),1.);
          r[6]=float4(weatherSky(sky,float4(0.),0.,true),1.);
          r[7]=float4(weatherSky(sky,float4(0.),1.,true),1.);
          float3 plate=float3(.18,.52,2.169), backing=float3(.18,.52,2.165);
          r[8]=objectClip(plate,(u.model*float4(plate,1)).xyz,u);
          r[9]=objectClip(backing,(u.model*float4(backing,1)).xyz,u);
          r[10]=float4(weatheredDash(wetStreetFrame(float2(45.,-63.)),.02),
                       weatheredDash(wetStreetFrame(float2(122.,-63.)),.02),
                       weatheredDash(wetStreetFrame(float2(-177.,-40.)),.02),
                       weatheredDash(wetStreetFrame(float2(45.,-62.)),.02));
          r[11]=float4(dippedLamp(float2(.61,8.),-.29,1.,0.).x,dippedLamp(float2(.61,8.),-.27,1.,0.).x,
                       dippedLamp(float2(.61,16.),0.,1.,0.).x,dippedLamp(float2(.61,8.),-.71,1.,0.).x);
      }
      """)
    let function = try XCTUnwrap(library.makeFunction(name:"wheelLightProbe"))
    let pipeline = try device.makeComputePipelineState(function:function)
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let out = try XCTUnwrap(device.makeBuffer(length:12*MemoryLayout<V4>.stride,options:.storageModeShared))
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    var uniforms = PlayUniform()
    let near: Float = 0.045, far: Float = 7500
    let projection = simd_float4x4(columns:([1,0,0,0],[0,1.8,0,0],
      [0,0,far/(near-far),-1],[0,0,near*far/(near-far),0]))
    uniforms.model = simd_float4x4(simd_quatf(angle:-1.60,axis:[0,1,0]))
    uniforms.model.columns.3 = [2150,2,365,1]
    var camera = uniforms.model.inverse
    camera.columns.3.z -= 6.6
    uniforms.vp = projection * camera
    uniforms.projectVehicle(matchMotion:true)
    XCTAssertEqual(uniforms.quality.z,0)
    uniforms.projectVehicle(matchMotion:false)
    XCTAssertEqual(uniforms.quality.z,1)
    uniforms.wheelPlane = [89,0.23,-0.11,1]
    uniforms.commuterFrames[3] = [-1.26,0.793,1,0]
    encoder.setComputePipelineState(pipeline)
    encoder.setBytes(&uniforms,length:MemoryLayout<PlayUniform>.stride,index:0)
    encoder.setBuffer(out,offset:0,index:1)
    let grid = MTLSize(width:1,height:1,depth:1)
    encoder.dispatchThreads(grid,threadsPerThreadgroup:grid)
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    let r = out.contents().assumingMemoryBound(to:V4.self)
    XCTAssertEqual(r[10],V4(1,0,1,0))
    XCTAssertGreaterThan(r[11].x,0.2)
    XCTAssertLessThan(r[11].x,r[11].y)
    XCTAssertLessThan(r[11].y-r[11].x,0.06)
    XCTAssertLessThan(r[11].z,r[1].z*0.4)
    XCTAssertEqual(r[11].w,0)
    let separation = r[9].z/r[9].w-r[8].z/r[8].w
    XCTAssertGreaterThan(separation,0.000008)
    XCTAssertLessThan(separation,0.000011)
    XCTAssertEqual(r[8].w,4.431,accuracy:0.001)
    XCTAssertEqual(r[0].x,0.793,accuracy:0.0001)
    XCTAssertEqual(r[0].y,-1.26,accuracy:0.0001)
    XCTAssertEqual(r[0].z,88.62297,accuracy:0.0001)
    XCTAssertGreaterThan(r[0].w,r[1].x)
    XCTAssertGreaterThan(r[1].x,0.5)
    XCTAssertEqual(r[1].y,0)
    XCTAssertGreaterThan(r[1].z,0.6)
    XCTAssertEqual(r[1].w,0)
    XCTAssertGreaterThan(r[2].z,0.20)
    XCTAssertGreaterThan(r[3].x,0.35)
    XCTAssertEqual(r[2].x+r[2].y+r[2].w+r[3].y+r[3].z+r[3].w,0)
    XCTAssertLessThan(simd_distance(r[4],r[5]),0.001)
    XCTAssertGreaterThan(simd_distance(r[4],r[6]),0.08)
    XCTAssertGreaterThan(r[6].y,r[7].y)
    for i in 4...7 {
      for j in 0...2 { XCTAssertTrue((0...2).contains(r[i][j])) }
    }
  }
}
