import AegisCore
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class ModernWindowsTests: XCTestCase {
  /// Intersect a Z-directed segment with a triangle without assuming winding.
  private func hit(_ point: SIMD2<Float>, from: Float, to: Float,
                   triangle: ArraySlice<QuarterVertex>) -> Bool {
    guard triangle.count == 3 else { return false }
    let p = triangle.map { $0.p }
    let a = SIMD2(p[0].x, p[0].y)
    let e0 = SIMD2(p[1].x, p[1].y) - a
    let e1 = SIMD2(p[2].x, p[2].y) - a
    let q = point - a
    func cross(_ u: SIMD2<Float>, _ v: SIMD2<Float>) -> Float { u.x * v.y - u.y * v.x }
    let determinant = cross(e0, e1)
    guard abs(determinant) > 0.000001, abs(to - from) > 0.000001 else { return false }
    let u = cross(q, e1) / determinant
    let v = cross(e0, q) / determinant
    guard u >= -0.00001, v >= -0.00001, u + v <= 1.00001 else { return false }
    let z = p[0].z + u * (p[1].z - p[0].z) + v * (p[2].z - p[0].z)
    let t = (z - from) / (to - from)
    return t >= 0 && t <= 1
  }

  func testFrontGlazingHasClearBidirectionalVisualOpeningsAndSolidCollision() throws {
    let scene = QuarterStreetscape.bungalow()
    let glass = try XCTUnwrap(scene.batches[.displayGlass])
    let opaque = scene.batches.filter { $0.key != .displayGlass }.flatMap { $0.value }
    func intersections(_ vertices: [QuarterVertex], point: SIMD2<Float>, from: Float, to: Float) -> Int {
      guard vertices.count.isMultiple(of: 3) else { return 0 }
      return stride(from: 0, to: vertices.count, by: 3).reduce(0) { count, i in
        count + (hit(point, from: from, to: to, triangle: vertices[i..<(i + 3)]) ? 1 : 0)
      }
    }

    for x: Float in [44.5, 55.5] {
      let sample = SIMD2<Float>(x, 1.68)
      for (from, to): (Float, Float) in [(-8.25, -7.55), (-7.55, -8.25)] {
        XCTAssertGreaterThan(intersections(glass, point: sample, from: from, to: to), 0,
                             "The front window needs a transparent pane from each side")
        XCTAssertEqual(intersections(opaque, point: sample, from: from, to: to), 0,
                       "Opaque wall or decorative geometry must not cover the pane")
      }
      let point = SIMD2<Float>(x, -7.9)
      XCTAssertTrue(KavyaBungalow.layout.pedestrianObstacles.contains { $0.contains(point) },
                    "The visual opening must remain a walking and camera barrier")
    }
  }
}
