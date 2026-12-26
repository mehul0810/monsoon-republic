import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class ApartmentWindowTests: XCTestCase {
  func testResidentialPanesStayBetweenTheFloorAndCeilingAndFaceTheStreet() throws {
    let layout = try DistrictLayout.loadQuarter()
    let kit = QuarterStreetscape(layout)
    let vertices = try XCTUnwrap(kit.batches[.apartmentWindow])
    XCTAssertGreaterThan(vertices.count / 6, 100)
    XCTAssertEqual(vertices.count % 6, 0)
    var normals = Set<SIMD3<Float>>()
    var balconyPanes = 0, groundPanes = 0, upperPanes = 0, galleryPanes = 0, returnPanes = 0
    for start in stride(from: 0, to: vertices.count, by: 6) {
      let a = vertices[start], b = vertices[start+1], c = vertices[start+2]
      func xyz(_ v: V4) -> V3 { [v.x, v.y, v.z] }
      let n = xyz(a.n), right = simd_cross(V3(0, 1, 0), n)
      normals.insert(n)
      let laneReturn = UInt32(a.tint.w.rounded()) & 0x10000 != 0
      if n.z == 1 {
        XCTAssertFalse(laneReturn)
        // Accessible ground floors have a collision-aligned front wall, so
        // their sealed pane sits just outside it; upper floors retain the
        // original recessed facade. Validate both rather than dropping either.
        let lot = try XCTUnwrap(CityPlan.lots.first {
          let isGround = abs(($0.bounds.upper.y + 0.058) - a.p.z) < 0.001 && abs(a.p.y - 1.02) < 0.001
          let isUpper = abs(($0.bounds.upper.y - 1.342) - a.p.z) < 0.001 && a.p.y >= 4.19
          return (isGround || isUpper) && ($0.bounds.lower.x...$0.bounds.upper.x).contains(a.p.x)
        })
        XCTAssertEqual(lot.use, .flats)
        if abs((lot.bounds.upper.y + 0.058) - a.p.z) < 0.001 { groundPanes += 1 }
        else { upperPanes += 1 }
        balconyPanes += 1
      } else if abs(n.x) == 1 {
        // Return panes face either lane. Each one remains above the ground
        // level and sits just outside its existing collision-aligned wall.
        if let lot = CityPlan.lots.first(where: { lot in
          let face = n.x < 0 ? lot.bounds.lower.x : lot.bounds.upper.x
          return lot.use == .flats && abs(face+n.x*0.038-a.p.x)<0.001 &&
            (lot.bounds.lower.y...lot.bounds.upper.y).contains(a.p.z)
        }) {
          XCTAssertEqual(lot.use,.flats)
          XCTAssertTrue(laneReturn)
          XCTAssertGreaterThanOrEqual(a.p.y,4.35)
          returnPanes += 1
        } else {
          // Original west galleries keep their exact established positions.
          XCTAssertEqual(n.x,1)
          XCTAssertFalse(laneReturn)
          let gallery = try XCTUnwrap([0, 25].first { index in
            let bounds = layout.buildings[index]
            return abs((bounds.upper.x - 0.2925) - a.p.x) < 0.001 &&
              (bounds.lower.y...bounds.upper.y).contains(a.p.z)
          })
          XCTAssertTrue([0, 25].contains(gallery))
          XCTAssertGreaterThanOrEqual(a.p.y, 3.86)
          galleryPanes += 1
        }
      }
      XCTAssertGreaterThan(simd_dot(simd_cross(xyz(b.p-a.p), xyz(c.p-a.p)), n), 0)
      XCTAssertEqual(simd_dot(xyz(b.p-a.p), right), b.uv.x-a.uv.x, accuracy: 0.0001)
      for v in vertices[start..<start+6] {
        XCTAssertEqual(v.tint, a.tint)
        XCTAssertLessThan(abs(v.uv.x), v.tint.x/2)
        XCTAssertGreaterThan(v.uv.y, 0)
        XCTAssertLessThan(v.uv.y, v.tint.y)
        XCTAssertGreaterThan(v.tint.z, 3)
      }
    }
    // The two original gallery buildings face east. Outer residential lots
    // put their balconies on the south elevation.
    XCTAssertEqual(normals, Set([V3(-1,0,0), V3(1,0,0), V3(0,0,1)]))
    XCTAssertGreaterThan(groundPanes, 0)
    XCTAssertGreaterThan(upperPanes, 0)
    XCTAssertGreaterThan(galleryPanes, 0)
    XCTAssertGreaterThan(returnPanes,0)
    print("Apartment panes: \(vertices.count / 6) total, \(balconyPanes) outer residential bays")
  }

  func testPaneCoordinatesStayRightHandedOnOppositeElevations() throws {
    for n: V3 in [[-1,0,0], [0,0,-1]] {
      var kit = QuarterStreetscape()
      kit.apartmentPane(center: .zero, outward: n, width: 1.6, height: 1.4,
                        sill: 0.9, bay: 3.1, storey: 2.96, building: 1, floor: 1, column: 2)
      let quad = try XCTUnwrap(kit.batches[.apartmentWindow])
      XCTAssertEqual(quad.count, 6)
      let delta = quad[1].p - quad[0].p
      XCTAssertEqual(simd_dot(V3(delta.x,delta.y,delta.z), simd_cross(V3(0,1,0), n)), 1.6, accuracy: 0.0001)
      XCTAssertEqual(quad[1].uv.x-quad[0].uv.x, 1.6, accuracy: 0.0001)
    }
  }

  func testFrontageReplayWalksOutsideTamarindCourt() throws {
    let layout = try DistrictLayout.loadQuarter()
    let court = try XCTUnwrap(CityPlan.lots.first { $0.name == "Tamarind court" })
    var steps: [Float] = []
    var studies = Set<String>()
    try QuarterMotionQA.tourCity(layout, frontageStudies: true) { state, name in
      guard name.hasPrefix("tamarind-") else { return }
      XCTAssertGreaterThan(state.scene.player.position.y, court.bounds.upper.y + 0.28)
      if name.hasPrefix("tamarind-pass-") { steps.append(state.scene.player.position.x) }
      else { studies.insert(name) }
    }
    XCTAssertEqual(steps.count, 60)
    XCTAssertGreaterThan(try XCTUnwrap(steps.first) - XCTUnwrap(steps.last), 1)
    XCTAssertEqual(studies, ["tamarind-oblique-east","tamarind-front-day","tamarind-front-wet-dusk","tamarind-oblique-west"])
  }

  func testGameShaderProjectsObliqueRaysAndSamplesTheBundledRooms() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires Metal") }
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let maps = try ApartmentRoomMaps.load(queue: queue)
    XCTAssertEqual(maps.arrayLength, 2)
    XCTAssertEqual(maps.mipmapLevelCount, 9)
    let fallback = try ApartmentRoomMaps.load(queue: queue, needed: false)
    XCTAssertEqual(fallback.arrayLength, 1)
    XCTAssertEqual(fallback.width, 1)
    let probe = """
    kernel void inspectApartment(texturecube_array<float> maps [[texture(0)]],
                                 constant float4 *parameters [[buffer(0)]],
                                 device float4 *result [[buffer(1)]],uint id [[thread_position_in_grid]]) {
        float3 ray=normalize(parameters[id].xyz);
        result[id]=float4(apartmentProbeDirection(float2(0.,1.48),ray,float3(4.,3.,4.)),1.);
        float3 view=float3(-ray.x,-ray.y,ray.z), n=float3(0,0,1);
        result[6+id]=float4(apartmentLight(float2(0.,1.48),float4(4,3,4,parameters[id].w),
                             n,view,float3(.2),0.,0.,maps,.003),1.);
        result[12+id]=float4(apartmentLight(float2(0.,1.48),float4(4,3,4,parameters[id].w),
                              n,view,float3(.2),1.,1.,maps,.003),1.);
    }
    """
    let library = try QuarterShader.makeLibrary(device, extra: probe)
    let pipe = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "inspectApartment")))
    let samples: [V4] = [[0,0,1,0], [1,0,1,0], [-1,0,1,0], [0,1,1,0], [1,0,0.00001,0], [0,0,1,32769]]
    let input = try XCTUnwrap(device.makeBuffer(bytes: samples, length: samples.count * MemoryLayout<V4>.stride))
    let output = try XCTUnwrap(device.makeBuffer(length: samples.count*3*MemoryLayout<V4>.stride, options: .storageModeShared))
    let cmd = try XCTUnwrap(queue.makeCommandBuffer())
    let enc = try XCTUnwrap(cmd.makeComputeCommandEncoder())
    enc.setComputePipelineState(pipe)
    enc.setTexture(maps, index: 0)
    enc.setBuffer(input, offset: 0, index: 0)
    enc.setBuffer(output, offset: 0, index: 1)
    enc.dispatchThreads(MTLSize(width: samples.count,height: 1,depth: 1), threadsPerThreadgroup: MTLSize(width: 1,height: 1,depth: 1))
    enc.endEncoding()
    cmd.commit()
    cmd.waitUntilCompleted()
    XCTAssertEqual(cmd.status, .completed)
    let result = output.contents().bindMemory(to: V4.self, capacity: samples.count*3)
    let expected: [V3] = [[0,0,2.04],[2,0,0.04],[-2,0,0.04],[0,1.52,-0.44],[2,0,-1.95998],[0,0,2.04]]
    for i in samples.indices {
      let hit = result[i], shaded = result[samples.count+i]
      XCTAssertLessThan(simd_distance(V3(hit.x,hit.y,hit.z),expected[i]), 0.0001)
      XCTAssertTrue(shaded.x.isFinite && shaded.y.isFinite && shaded.z.isFinite)
    }
    XCTAssertGreaterThan(simd_distance(result[6], result[11]), 0.01)
    XCTAssertEqual(result[10].x, 0.2, accuracy: 0.0001)
    XCTAssertLessThan(result[12].x, result[6].x)
    XCTAssertGreaterThan(result[17].x, result[11].x)
  }
}
