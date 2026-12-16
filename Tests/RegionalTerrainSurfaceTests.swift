import AegisCore
import Metal
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class RegionalTerrainSurfaceTests: XCTestCase {
  private func probe(count: Int, field: RegionalRoofField? = nil, source: String) throws -> [SIMD4<Float>] {
    guard RegionalAtlas.landscape else { throw XCTSkip("Requires MR_LANDSCAPE=1") }
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let library = try QuarterShader.makeLibrary(device, extra: source)
    let kernel = try XCTUnwrap(library.makeFunction(name: "groundProbe"))
    let state = try device.makeComputePipelineState(function: kernel)
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let buffer = try XCTUnwrap(device.makeBuffer(length: count * MemoryLayout<SIMD4<Float>>.stride,
                                                options: .storageModeShared))
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(state)
    if let field { encoder.setTexture(try XCTUnwrap(field.texture(device)),index:0) }
    encoder.setBuffer(buffer, offset: 0, index: 0)
    let one = MTLSize(width: 1, height: 1, depth: 1)
    encoder.dispatchThreads(one, threadsPerThreadgroup: one)
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status, .completed)
    let values = UnsafeBufferPointer(start: buffer.contents().assumingMemoryBound(to: SIMD4<Float>.self),
                                     count: count)
    return withExtendedLifetime(buffer) { Array(values) }
  }

  func testCookedGroundKeepsSnowSoilAndWaterlineDistinct() throws {
    let result = try probe(count: 9, source: """
      kernel void groundProbe(device float4 *out [[buffer(0)]]) {
        float4 base=float4(.35,.42,.15,.79), zone=float4(.2,0.,0.,1.);
        float3 high=float3(37.,3900.,-52.), field=float3(117.,32.,-61.);
        float3 up=float3(0.,1.,0.), ledge=float3(1.,0.,0.), span=float3(.04);
        auto wall=aegis_land::contour_ground(base,high,ledge,span,zone,0.,0.,false,3.);
        out[0]=aegis_land::contour_ground(base,high,up,span,zone,0.,0.,false,3.).surface;
        out[1]=wall.surface;
        out[2]=float4(wall.normal,length(wall.normal));
        out[3]=aegis_land::contour_ground(base,field,up,span,zone,0.,0.,false,3.).surface;
        out[4]=aegis_land::contour_ground(base,field,up,span,zone,0.,1.,false,3.).surface;
        out[5]=aegis_land::contour_ground(base,field,up,span,zone,33.,0.,true,3.).surface;
        out[6]=aegis_land::contour_ground(base,field,up,span,zone,0.,1.,false,0.).surface;
        zone.y=1.;
        out[7]=aegis_land::contour_ground(base,field,up,span,zone,0.,0.,false,3.).surface;
        out[8]=aegis_land::contour_ground(base,field,up,span,zone,0.,0.,true,3.).surface;
      }
      """)
    for value in result {
      for index in 0..<4 { XCTAssertTrue(value[index].isFinite) }
    }
    XCTAssertGreaterThan(result[0].z,result[1].z+0.2)
    XCTAssertEqual(result[2].w,1,accuracy:0.001)
    XCTAssertGreaterThan(result[2].x,0.5)
    XCTAssertLessThan(result[4].y,result[3].y)
    XCTAssertLessThan(result[4].w,result[3].w)
    XCTAssertLessThan(result[5].w,result[4].w)
    XCTAssertEqual(result[6],[0.35,0.42,0.15,0.79])
    XCTAssertNotEqual(result[7],result[3])
    XCTAssertEqual(result[7],result[8])
  }

  func testReceiverShadingAndResolvedBlinds() throws {
    let results = try probe(count: 8, source: """
      kernel void groundProbe(device float4 *out [[buffer(0)]]) {
        float4 base=float4(.55,.46,.3,.77), grain=float4(.36,.62,.83,.75);
        float2 point=float2(22.27,1.4);
        for(uint j=1;j<=32;++j) {
          float2 next=float2(float(j),.5);
          if(aegis_land::value(next*float2(.71,.106))>.84) point=next;
        }
        float mid=aegis_land::roof_transition(float3(.855,0,.5));
        out[7]=float4(aegis_land::roof_transition(float3(0,0,.5)),mid,
                      aegis_land::roof_transition(float3(.999,0,.5)),
                      aegis_land::roof_transition(float3(0,0,1.)));
        out[0]=aegis_land::weathered_render(base,grain,point,-1.,.8,.4);
        out[1]=aegis_land::weathered_render(base,grain,point,.02,0.,.4);
        out[2]=aegis_land::weathered_render(base,grain,point,.02,1.,.0);
        out[3]=aegis_land::weathered_render(base,grain,point,.02,1.,1.);
        out[4]=float4(aegis_land::stripe_coverage(0.,.4,.1),
                      aegis_land::stripe_coverage(.5,.4,.1),
                      aegis_land::stripe_coverage(.4,.4,3.),
                      aegis_land::stripe_coverage(.4,.4,NAN));
        float mean=0., farVariation=0.;
        for(uint j=0;j<64;++j) {
            float phase=(float(j)+.5)/64.;
            mean+=aegis_land::stripe_coverage(phase,.4,1./64.);
            farVariation+=abs(aegis_land::stripe_coverage(phase,.4,2.)-.4);
        }
        out[5]=float4(mean/64.,farVariation,0.,1.);
        out[6]=aegis_land::weathered_render(base,grain,float2(NAN),.1,.9,1.);
      }
      """)
    XCTAssertEqual(results[0],[0.55,0.46,0.30,0.77])
    XCTAssertEqual(results[6],results[0])
    for i in 0..<4 {
      XCTAssertEqual(results[7][i],[Float(0),0.5,1,1][i],accuracy:0.001)
    }
    XCTAssertNotEqual(results[1],results[2])
    XCTAssertLessThan(results[3].x,results[2].x)
    XCTAssertLessThan(results[3].w,results[2].w)
    for i in 0..<4 {
      XCTAssertEqual(results[4][i],[Float(1),0,0.4,0.4][i],accuracy:0.0001)
    }
    XCTAssertEqual(results[5].x,0.4,accuracy:0.0001)
    XCTAssertEqual(results[5].y,0,accuracy:0.0001)
  }

  func testRoofFieldBudgetOccludedReceiverAndOpenSky() throws {
    try XCTSkipUnless(RegionalAtlas.landscape)
    var map = RegionalRoofField()
    XCTAssertEqual(map.pixels.count * MemoryLayout<SIMD4<UInt8>>.stride,6_000_000)
    let plot = Bounds([4,-16],[24,16])
    XCTAssertFalse(map.stamp(plot,top:.nan,color:.zero))
    XCTAssertFalse(map.stamp(plot,top:999,color:.zero))
    XCTAssertFalse(map.stamp(plot,top:4,color:[1.1,0,0]))
    XCTAssertFalse(map.stamp(Bounds([-3001,-400],[0,0]),top:7,color:.zero))
    XCTAssertEqual(map.stamps,0)
    XCTAssertTrue(map.stamp(plot,top:38,color:[1,0.2,0.1]))
    XCTAssertTrue(map.stamp(plot,top:4,color:[0.1,0.2,1]))
    let results = try probe(count: 4, field:map, source: """
      kernel void groundProbe(device float4 *out [[buffer(0)]],texture2d<float> roofs [[texture(0)]]) {
        float4 uv=float4(.5,.75,1./6000.,1./4000.);
        float2 heights=float2(-8.,255.);
        float3 sun=normalize(float3(1.,.4,0.));
        for(uint j=0;j<2;++j) {
          float3 p=float3(0.,1.+60.*float(j),0.);
          out[j]=aegis_land::roof_irradiance(roofs,p,float3(0,1,0),uv,heights,9.);
          out[j+2]=float4(aegis_land::roof_visibility(roofs,p,sun,uv,heights,6.),
                          aegis_land::roof_visibility(roofs,p,-sun,uv,heights,6.),
                          aegis_land::roof_visibility(roofs,p,sun,uv,heights,-1.),
                          aegis_land::roof_probe(roofs,float2(-1),p.y,heights,10.).w);
        }
      }
      """)
    XCTAssertLessThan(results[0].w,0.9)
    XCTAssertGreaterThan(results[0].x,results[0].z)
    XCTAssertEqual(results[1],[0,0,0,1])
    XCTAssertLessThan(results[2].x,0.2)
    XCTAssertEqual(results[3],[1,1,1,0])
    for _ in map.stamps..<RegionalRoofField.maxStamps {
      XCTAssertTrue(map.stamp(plot,top:3,color:.zero))
    }
    XCTAssertFalse(map.stamp(plot,top:5,color:.zero))
    let field = RegionalRoofField.region()
    XCTAssertGreaterThan(field.stamps,RegionalAtlas.infillBlocks.count)
    for home in RegionalHomes.homes {
      let site = RegionalAtlas.sites[home.siteIndex]
      let p = (site.center - RegionalAtlas.bounds.lower)/RegionalRoofField.pitch
      let index = Int(p.x)+Int(p.y)*RegionalRoofField.width
      XCTAssertEqual(Float(field.pixels[index].w), (home.floorY+site.height+8).rounded())
    }
  }

  func testDistantEnamelStaysAheadOfBacking() throws {
    let values = try probe(count: 9, source: """
      kernel void groundProbe(device float4 *out [[buffer(0)]]) {
        // A 35 mm enamel relief, 48 m in front of a camera 2 km from origin.
        float4x4 vp=float4x4(float4(1,0,0,0),float4(0,1,0,0),
                             float4(0,0,-1.000006,-1),float4(0,0,2047.9673,2048));
        out[0]=districtProject(vp,float4(1.,2.,2000.,1.));
        out[1]=districtProject(vp,float4(1.,2.,2000.035,1.));
        out[2]=districtProject(float4x4(1.),float4(2.,3.,.42,1.));
        // A diagonal camera is sensitive to cancellation even when an
        // axis-aligned depth ordering test passes with a naive projection.
        float4x4 oblique=float4x4(float4(.70710677,0,-.707111001,-.707106769),
                                  float4(0,1,0,0),float4(-.70710677,0,-.707111001,-.707106769),
                                  float4(-1084,0,1810.1591796875,1810.193359375));
        float4 position=float4(2012.625,2.,479.375,1.);
        out[3]=districtProject(oblique,position,5);
        int rigid[5]={0,10,14,15,22};
        for(int slot=0;slot<5;++slot) {
          out[4+slot]=districtProject(oblique,position,rigid[slot])-oblique*position;
        }
      }
      """)
    XCTAssertEqual(values[0].x,1)
    XCTAssertEqual(values[0].y,2)
    XCTAssertEqual(values[0].w,48)
    XCTAssertLessThan(values[1].z/values[1].w,values[0].z/values[0].w)
    XCTAssertEqual(values[2],[2,3,0.42,1])
    for i in 4..<9 { XCTAssertEqual(values[i],.zero) }
    let sum = 2012.625 + 479.375
    let z = Double(Float(-0.707111001))*sum + 1810.1591796875
    let w = Double(Float(-0.707106769))*sum + 1810.193359375
    XCTAssertEqual(Double(values[3].z)/Double(values[3].w),z/w,accuracy:2e-7)
  }

  func testClimateSlopeAndFloodPlainUseLocalInputs() throws {
    let values = try probe(count: 38, source: """
      kernel void groundProbe(device float4 *out [[buffer(0)]]) {
        float4 base=float4(.3,.4,.2,.8);
        float3 up=float3(0,1,0), span=float3(.09,.01,.09);
        float3 p=float3(660,2,180);
        float4 coast=aegis_land::field(p.xz);
        out[0]=aegis_land::terrain_surface(base,p,up,span,coast,1.99,0);
        out[1]=aegis_land::terrain_surface(base,p,up,span,coast,-4,0);
        out[2]=aegis_land::terrain_surface(base,p,up,span,coast,-4,1);
        out[3]=aegis_land::terrain_surface(base,p,up,-span,coast,-4,0);
        p=float3(1570,1100,-2620);
        float4 alpine=aegis_land::field(p.xz);
        out[4]=aegis_land::terrain_surface(base,p,up,span,alpine,0,0);
        out[5]=aegis_land::terrain_surface(base,p,float3(1,0,0),span,alpine,0,0);
        for(uint i=0;i<32;++i) {
          p=float3(-535+float(i)*5.,85,-1560);
          out[6+i]=aegis_land::terrain_surface(base,p,up,span,aegis_land::field(p.xz),11,0);
        }
      }
      """)
    for value in values {
      for channel in 0..<4 { XCTAssertTrue((0...1).contains(value[channel])) }
    }
    XCTAssertLessThan(values[0].w, values[1].w)
    XCTAssertLessThan(values[2].w, values[1].w)
    XCTAssertLessThan(values[2].y, values[1].y)
    XCTAssertEqual(values[3], [0.3,0.4,0.2,0.8])
    XCTAssertGreaterThan(values[4].z - values[5].z, 0.2)
    let greens = values.dropFirst(6).map(\.y)
    XCTAssertGreaterThan(try XCTUnwrap(greens.max()) - XCTUnwrap(greens.min()), 0.05)
  }

  func testCloudProjectionAndFilteredWindSlopes() throws {
    let values = try probe(count: 22, source: """
      kernel void groundProbe(device float4 *out [[buffer(0)]]) {
        float3 ray=float3(.6,.8,0), eye=float3(120,60,-140);
        for(uint i=0;i<2;++i) {
          float3 origin=eye+ray*(250.*float(i));
          out[i]=float4(aegis_land::cloud_uv(origin,ray,6.),
                        aegis_land::deck(origin,ray,6.,.4));
        }
        float3 horizon=float3(1,0,0);
        out[2]=float4(aegis_land::cloud_uv(float3(0),horizon,0.),
                      aegis_land::deck(float3(0),horizon,0.,1.));
        float2 anchor=float2(12.317,-33.142);
        out[3]=float4(aegis_land::wind_chop(anchor,3.,-.01),
                      aegis_land::wind_chop(anchor,3.,NAN));
        out[4]=float4(aegis_land::wind_chop(anchor,3.,1.62),
                      aegis_land::wind_chop(anchor,3.,4.));
        float2 fine=aegis_land::wind_chop(anchor,3.,.18999)-aegis_land::wind_chop(anchor,3.,.19001);
        float2 medium=aegis_land::wind_chop(anchor,3.,.51999)-aegis_land::wind_chop(anchor,3.,.52001);
        out[5]=float4(fine,medium);
        for(uint i=0;i<16;++i) {
          float2 p=anchor+float2(float(i%4),float(i/4))*.82;
          out[6+i]=float4(aegis_land::wind_chop(p,3.,.72),
                          aegis_land::wind_chop(p,3.,1.02));
        }
      }
      """)
    for caseIndex in 0..<3 {
      let value = values[caseIndex]
      XCTAssertTrue(value.x.isFinite && value.y.isFinite)
      XCTAssertTrue((0...1).contains(value.z) && (0...1).contains(value.w))
    }
    for channel in 0..<4 {
      XCTAssertEqual(values[0][channel], values[1][channel], accuracy: channel < 2 ? 0.00001 : 0.0001)
      XCTAssertEqual(values[5][channel], 0, accuracy: 0.00002)
    }
    // A horizontal ray from sea level intersects the outer cloud shell
    // at the second leg of this right triangle.
    XCTAssertEqual(values[2].x, (Float(12.08 * 12.08) - 121).squareRoot(), accuracy: 0.00001)
    XCTAssertEqual(values[2].y, 0, accuracy: 0.00001)
    XCTAssertEqual(values[3], .zero)
    XCTAssertEqual(values[4], .zero)
    var area: Float = 0
    for i in 6..<values.count {
      let a = values[i], b = values[i == 6 ? values.count - 1 : i - 1]
      // Only the lowest octave remains. Its smoothstep gains at one
      // quarter and halfway through the transition are 27/32 and 1/2.
      XCTAssertEqual(a.z, a.x * 16 / 27, accuracy: 0.00001)
      XCTAssertEqual(a.w, a.y * 16 / 27, accuracy: 0.00001)
      area += abs(a.x * b.y - a.y * b.x)
    }
    XCTAssertGreaterThan(area, 0.001, "Wave normals must not all align to a single train")
  }
}
