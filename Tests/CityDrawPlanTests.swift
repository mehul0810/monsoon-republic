import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class CityDrawPlanTests: XCTestCase {
  func testOutdoorSurfacesRequireTheWholeRoomOutsideEachView() {
    func outside(_ view:simd_float4x4, _ x:Float, _ opening:Float = 0) -> Bool {
      QuarterPlayRenderer.excludesTeaRoom(StaticClipPlanes(worldToClip:view),
        minimum:[x,0,0,opening],maximum:[x+4,3,2,1])
    }
    let camera = matrix_identity_float4x4
    XCTAssertFalse(outside(camera,0))
    XCTAssertFalse(outside(camera,1.04))
    XCTAssertFalse(outside(camera,2,1.2))
    XCTAssertTrue(outside(camera,2))
    var mirror = camera
    mirror.columns.3.x = -3
    XCTAssertFalse(outside(mirror,2))
    mirror.columns.0.y = .nan
    XCTAssertFalse(outside(mirror,12))
    XCTAssertFalse(outside(camera,.nan))
    XCTAssertFalse(outside(camera,12,-1))
  }

  func testParkedBoundsIncludeEveryShippedWheelAndKeepInvalidTransformsVisible() throws {
    for vehicle in ParkedVehicle.allCases {
      let catalog = try vehicle.load()
      let meshes = try vehicle.meshes(catalog)
      let point = catalog.parkedXZ
      var model = simd_float4x4(simd_quatf(angle:catalog.yaw,axis:[0,1,0]))
      model.columns.3 = [point.x,RegionalAtlas.surface(point),point.y,1]
      let wheels = catalog.wheels.map { p -> simd_float4x4 in
        var wheel = simd_float4x4(simd_quatf(angle:p.x < 0 ? .pi : 0,axis:[0,1,0]))
        wheel.columns.3 = SIMD4(p,1)
        return model * wheel
      }
      func box(_ models:[simd_float4x4]) -> StaticClipBounds? {
        QuarterPlayRenderer.parkedBounds(body:meshes.body,model:model,wheel:meshes.wheel,wheels:models)
      }
      let bounds = try XCTUnwrap(box(wheels))
      for (mesh,transform) in [(meshes.body,model)] + wheels.map({ (meshes.wheel,$0) }) {
        for v in mesh.vertices {
          let p = transform * SIMD4(v.position,1)
          let x = SIMD3(p.x,p.y,p.z)
          XCTAssertTrue((x-bounds.minimum).min() >= 0 && (bounds.maximum-x).min() >= 0)
        }
      }
      var bad = matrix_identity_float4x4
      bad.columns.3.x = .nan
      XCTAssertNil(box(wheels+[bad]))
      var view = matrix_identity_float4x4
      view.columns.3 = [-point.x,-model.columns.3.y,-point.y,1]
      XCTAssertFalse(try XCTUnwrap(StaticClipPlanes(worldToClip:view)).excludes(bounds))
      view.columns.3.x += 100
      XCTAssertTrue(try XCTUnwrap(StaticClipPlanes(worldToClip:view)).excludes(bounds))
    }
  }

  func testConsecutiveRangesShareDrawsAndPreserveTriangleOrder() throws {
    let size = CityDrawPlan.batch
    let inside = try XCTUnwrap(StaticClipBounds(minimum:[-0.3,-0.2,0.3],maximum:[0,0.4,0.8]))
    let behind = try XCTUnwrap(StaticClipBounds(minimum:[-0.4,0,-2],maximum:[0.4,0.4,-1]))
    let planes = try XCTUnwrap(StaticClipPlanes(worldToClip:matrix_identity_float4x4))
    for mask: Int in 0..<128 {
      let count = 6*size+9
      let plan = try XCTUnwrap(CityDrawPlan(count:count,active:true) { range in
        (mask & (1 << (range.lowerBound/size))) == 0 ? inside : behind
      })
      var actual = [Int]()
      var last = -1
      let result = plan.encode(planes) { start,count in
        XCTAssertGreaterThan(start,last)
        XCTAssertTrue(start.isMultiple(of:3) && count.isMultiple(of:3) && count>0)
        last = start+count
        actual.append(contentsOf:stride(from:start,to:last,by:3))
      }
      let expected = stride(from:0,to:count,by:3).filter { (mask & (1 << ($0/size))) == 0 }
      XCTAssertEqual(actual,expected)
      XCTAssertEqual(result.skipped,mask.nonzeroBitCount)
      XCTAssertEqual(result.submittedVertices,expected.count*3)
      XCTAssertEqual(result.submittedVertices+result.avoidedVertices,count)
    }
  }

  func testUnknownBoundsAndInvalidCamerasKeepGeometry() throws {
    let size = CityDrawPlan.batch
    XCTAssertNil(CityDrawPlan(count:2,active:true) { _ in nil })
    XCTAssertNil(CityDrawPlan(count:4097*size,active:true) { _ in XCTFail(); return nil })
    for enabled in [false,true] {
      let plan = try XCTUnwrap(CityDrawPlan(count:size+3,active:enabled) { _ in
        XCTAssertTrue(enabled)
        return nil
      })
      for planes in [nil,StaticClipPlanes(worldToClip:matrix_identity_float4x4)] {
        let report = plan.encode(planes) { start,count in
          XCTAssertEqual(start,0)
          XCTAssertEqual(count,size+3)
        }
        XCTAssertEqual(report.draws,1)
        XCTAssertEqual(report.avoidedVertices,0)
      }
    }
  }
}
