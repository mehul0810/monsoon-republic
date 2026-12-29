import AegisAssets
import AegisCore
import XCTest
import MonsoonAssets
import simd
@testable import MonsoonApplication

// Project the actual corneal triangle, including its UV rays. Check the nearest
// surface at the pupil against the posed lids, separately from skin clearance.
private struct PupilLine {
  typealias Eye = QuarterPlayRenderer.FittedEye

  let points: [QuarterVertex]
  let ids: [UInt16]

  init(_ mesh: CompactEyes) {
    points = mesh.points
    ids = mesh.indices
  }

  private func xyz(_ p: V4) -> V3 { V3(p.x,p.y,p.z) }

  func pupil(eye: Eye, rotation: simd_quatf) -> V3? {
    let optic = rotation.act(eye.axis)
    let up = simd_normalize(simd_cross(optic,rotation.act([1,0,0])))
    let right = simd_cross(up,optic)
    func uv(_ v: QuarterVertex) -> V3 {
      V3(simd_dot(xyz(v.uv),right),simd_dot(xyz(v.uv),up),0)
    }
    for i in stride(from:0,to:ids.count,by:3) {
      let a = points[Int(ids[i])]
      if a.tint.w != CompactEyes.Surface.cornea.rawValue || (a.p.x < 0) != (eye.pivot.x < 0) { continue }
      let b = points[Int(ids[i+1])], c = points[Int(ids[i+2])]
      if let w = barycentric(.zero,uv(a),uv(b),uv(c)) {
        return xyz(a.p)*w.x + xyz(b.p)*w.y + xyz(c.p)*w.z
      }
    }
    return nil
  }

  private func barycentric(_ p: V3,_ a: V3,_ b: V3,_ c: V3) -> V3? {
    let u = b-a, v = c-a, d = p-a
    let determinant = u.x*v.y-u.y*v.x
    guard abs(determinant) > 1e-12 else { return nil }
    let x = (d.x*v.y-d.y*v.x)/determinant
    let y = (u.x*d.y-u.y*d.x)/determinant
    return x >= -1e-5 && y >= -1e-5 && x+y <= 1.00001 ? [1-x-y,x,y] : nil
  }

  func lidDepth(at p: V3, blink: Float) -> Float {
    var front = -Float.infinity
    func posed(_ index: Int) -> V3 {
      let v = points[Int(ids[index])]
      return xyz(v.p)+blink*xyz(v.tint)+V3(0,0,v.uv.z*4*blink*(1-blink))
    }
    for i in stride(from:0,to:ids.count,by:3) {
      let layer = points[Int(ids[i])].tint.w
      guard layer == CompactEyes.Surface.lid.rawValue else { continue }
      let a = posed(i), b = posed(i+1), c = posed(i+2)
      if let w = barycentric(p,a,b,c) {
        front = max(front,a.z*w.x+b.z*w.y+c.z*w.z)
      }
    }
    return front-p.z
  }
}

final class CompactOpticsTests: XCTestCase {
  @MainActor func testOpticalCenterFollowsMeasuredPigmentAndFullBlinkCoversTheCornea() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let eyes = QuarterPlayRenderer.fittedEyes(actor)
      let fit = try XCTUnwrap(QuarterPlayRenderer.PortraitFit(eyes:eyes,skin:actor.skin,hero:false))
      let lens = try XCTUnwrap(CompactEyes(fit))
      XCTAssertEqual(lens.closureHeight,0.224,accuracy:0.001)
      let restRadius = try XCTUnwrap(lens.points.map { simd_length(V3($0.p.x,$0.p.y,$0.p.z)) }.max())
      XCTAssertGreaterThanOrEqual(lens.bindRadius,restRadius)
      XCTAssertLessThan(lens.bindRadius,restRadius+0.03)
      let chart = PupilLine(lens)
      let cornea = chart.points.filter { $0.tint.w == 0 }
      XCTAssertEqual(cornea.count,594)
      XCTAssertEqual(chart.points.filter { $0.tint.w == CompactEyes.Surface.lid.rawValue }.count,2*2*33*7)
      XCTAssertTrue(chart.ids.allSatisfy { Int($0) < chart.points.count })
      var covered = [Int]()
      for blink: Float in [0,0.25,0.5,0.75,1] {
        let depths = cornea.map { v in chart.lidDepth(at:V3(v.p.x,v.p.y,v.p.z),blink:blink) }
        covered.append(depths.filter { $0>0 }.count)
        if blink == 1 { XCTAssertGreaterThan(try XCTUnwrap(depths.min()),0.0002,name) }
      }
      XCTAssertLessThan(covered[0],150)
      for (a,b) in zip(covered,covered.dropFirst()) { XCTAssertGreaterThan(b,a) }
      for aim: SIMD2<Float>? in [nil,[-0.15,-0.08],[0.15,0.08],[0,0],[0.15,-0.08],[-0.15,0.08]] {
        var gaze = GreetingEyes()
        for _ in 0..<30 { gaze.advance(aim,distance:1.1,actorID:41) }
        for eye in eyes {
          let center = (eyes[0].pivot+eyes[1].pivot)*0.5
          let rotation = gaze.rotation(offset:eye.pivot-center,axis:eye.axis)
          let p = try XCTUnwrap(chart.pupil(eye:eye,rotation:rotation))
          let ray = simd_normalize(p-(eye.pivot+fit.shift))
          XCTAssertGreaterThan(simd_dot(ray,rotation.act(eye.axis)),0.99999,name)
          XCTAssertLessThan(chart.lidDepth(at:p,blink:0),0)
          XCTAssertGreaterThan(chart.lidDepth(at:p,blink:1),0.0002)
        }
      }
    }
  }
}
