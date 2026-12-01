import MonsoonAssets
import XCTest
import simd

@testable import MonsoonApplication

final class PhotoWheelGripTests: XCTestCase {
  func testBothHandsFollowTheRimFromLockToLock() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya-photo")
    let poses = try Data(contentsOf: DistrictDecoration.quarterResource("kavya-photo", extension: "poses"))
    let count = mesh.vertices.count
    guard poses.count == 16 + 12 * 12 * count * 12 else { return XCTFail("Unexpected pose bank") }
    let radius: Float = 0.1735, height = hypot(radius, 0.055)
    let up = simd_normalize(V3(0, radius, -0.055))
    func wheelGap(_ point: V3) -> Float {
      let d = point - DriverSteeringPose.center
      let y = simd_dot(d,up)
      let angle = atan2(y / height, d.x / radius)
      let nearest = V3(radius * cos(angle),0,0) + up * (height * sin(angle))
      return simd_length(d-nearest) - 0.0145
    }
    func sample(_ frame: Int, _ i: Int) -> V3 {
      let start = 16 + ((5*12 + frame)*count + i)*12
      return poses.withUnsafeBytes { bytes in
        func metres(_ offset: Int) -> Float {
          Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: start+offset, as: Int16.self))) / 1000
        }
        return DriverEntry.seat + V3(-metres(0),metres(2),-metres(4))
      }
    }
    for side: Float in [-1,1] {
      // Distal hand surface in the photo cast's A pose. Count UV seam copies once.
      let surface = Set(mesh.vertices.indices.filter { i in
        let p = mesh.vertices[i].position
        return p.x*side > 0.32 && (0.66...0.82).contains(p.y)
      })
      var seen = Set<V3>()
      let fingers = surface.sorted().filter { seen.insert(mesh.vertices[$0].position).inserted }
      let triangles = stride(from: 0, to: mesh.indices.count, by: 3).compactMap { start -> SIMD3<Int>? in
        let triangle = SIMD3(Int(mesh.indices[start]), Int(mesh.indices[start+1]), Int(mesh.indices[start+2]))
        return surface.contains(triangle.x) && surface.contains(triangle.y) && surface.contains(triangle.z)
          ? triangle : nil
      }
      XCTAssertGreaterThan(triangles.count, 10)
      XCTAssertGreaterThan(fingers.count, 30)
      let neutral = fingers.map { sample(0,$0) }
      for tick in -10...10 {
        let steering = DriverSteeringPose(frontWheelAngle: Float(tick)/10 * QuarterSession.lowSpeedSteeringLock)
        let key = (12 + steering.cycle*12).truncatingRemainder(dividingBy:12)
        let first = Int(floor(key)), mix = key-Float(first)
        let undo = steering.transform.inverse
        var close = 0, drift: Float = 0
        func wheelPoint(_ i: Int) -> V3 {
          let car = simd_mix(sample(first,i),sample((first+1)%12,i),V3(repeating:mix))
          let unturned = undo * SIMD4<Float>(car,1)
          return V3(unturned.x,unturned.y,unturned.z)
        }
        for (j,i) in fingers.enumerated() {
          let rest = wheelPoint(i)
          let gap = wheelGap(rest)
          if abs(gap) < 0.006 { close += 1 }
          drift = max(drift,simd_distance(rest,neutral[j]))
        }
        var minimumGap = Float.infinity
        for triangle in triangles {
          let a = wheelPoint(triangle.x), b = wheelPoint(triangle.y), c = wheelPoint(triangle.z)
          for u in 0...4 {
            for v in 0...(4-u) {
              let p = a * Float(u) + b * Float(v) + c * Float(4-u-v)
              minimumGap = min(minimumGap, wheelGap(p / 4))
            }
          }
        }
        XCTAssertGreaterThan(minimumGap, -0.002, "Finger surface penetrated the rim at steering step \(tick)")
        XCTAssertGreaterThanOrEqual(close, 3, "Missing finger contact at steering step \(tick)")
        XCTAssertLessThan(drift, 0.003, "Hand slipped at steering step \(tick)")
      }
    }
  }
}
