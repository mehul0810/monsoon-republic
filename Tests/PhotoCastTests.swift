import Foundation
import MonsoonAssets
import simd
import XCTest

@testable import MonsoonApplication

final class PhotoCastTests: XCTestCase {
  func testPhotoWalkStaysUprightAndAlternatesGroundContacts() throws {
    for actor in ["kavya-photo", "idris-photo"] {
      let mesh = try DistrictDecoration.authoredMesh(actor)
      let count = mesh.vertices.count
      XCTAssertLessThanOrEqual(count, 4096)
      let file = try Data(contentsOf: DistrictDecoration.quarterResource(actor, extension: "poses"))
      let samples = 12, frameBytes = count * 12
      XCTAssertEqual(file.prefix(4), Data("KVP1".utf8))
      let clipCount = actor == "kavya-photo" ? 12 : 6
      guard file.count == 16 + frameBytes * samples * clipCount else {
        XCTFail("Unexpected pose bank size for \(actor)")
        continue
      }
      let boneBase = file.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }
      XCTAssertEqual(boneBase, UInt32(count))

      func profile(clip: Int, sample: Int) -> (head: Int16, minimum: Int16, leftSole: Int16, rightSole: Int16) {
        let start = 16 + (clip * samples + sample) * frameBytes
        return file.withUnsafeBytes { bytes in
          var head = Int16.min, minimum = Int16.max
          var left = Int16.max, right = Int16.max
          for (index, vertex) in mesh.vertices.enumerated() {
            let y = Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: start + index * 12 + 2, as: Int16.self))
            head = max(head, y)
            minimum = min(minimum, y)
            if vertex.position.y < 0.035 {
              if vertex.position.x > 0.05 { left = min(left, y) }
              if vertex.position.x < -0.05 { right = min(right, y) }
            }
          }
          return (head, minimum, left, right)
        }
      }
      let standing = profile(clip: 0, sample: 0).head
      var leftSwings = false, rightSwings = false
      for step in 0..<samples {
        let frame = profile(clip: 1, sample: step)
        XCTAssertEqual(frame.minimum, 0, actor)
        XCTAssertLessThan(Int(standing) - Int(frame.head), 95, actor)
        leftSwings = leftSwings || (frame.leftSole > 40 && frame.rightSole < 12)
        rightSwings = rightSwings || (frame.rightSole > 40 && frame.leftSole < 12)
      }
      XCTAssertTrue(leftSwings && rightSwings, actor)
    }
  }

  func testShirtEdgesStayTogetherThroughLocomotionAndSteering() throws {
    for actor in ["kavya-photo", "idris-photo"] {
      let mesh = try DistrictDecoration.authoredMesh(actor)
      let shirt = try XCTUnwrap(mesh.submeshes.first { $0.material.rawValue == 3 })
      let indices = mesh.indices[shirt.indexRange].map(Int.init)
      let poses = try Data(contentsOf: DistrictDecoration.quarterResource(actor, extension: "poses"))
      let count = mesh.vertices.count
      let clips = actor == "kavya-photo" ? 12 : 6
      guard poses.count == 16 + clips * 12 * count * 12 else {
        XCTFail("Malformed pose bank for \(actor)")
        continue
      }
      let checkedClips = actor == "kavya-photo" ? [1, 2, 5, 10] : [1, 2, 3, 4, 5]
      for clip in checkedClips {
        var maximum: Float = 0
        for frame in 0..<12 {
          let start = 16 + (clip * 12 + frame) * count * 12
          let posed = poses.withUnsafeBytes { bytes in
            (0..<count).map { index -> SIMD3<Float> in
              func metres(_ offset: Int) -> Float {
                let raw = bytes.loadUnaligned(fromByteOffset: start + index * 12 + offset, as: Int16.self)
                return Float(Int16(littleEndian: raw)) / 1000
              }
              return [metres(0), metres(2), metres(4)]
            }
          }
          for i in stride(from: 0, to: indices.count, by: 3) {
            for corner in 0..<3 {
              let a = indices[i + corner], b = indices[i + (corner + 1) % 3]
              let rest = simd_distance(mesh.vertices[a].position, mesh.vertices[b].position)
              maximum = max(maximum, simd_distance(posed[a], posed[b]) - rest)
            }
          }
        }
        // Build 46 stretched a shirt edge 12 cm walking and 37 cm at the wheel.
        XCTAssertLessThan(maximum, 0.065, "\(actor) clip \(clip)")
      }
    }
  }

  func testIdrisRegionalPoseBankAddsDistinctTurnGreetingRunAndSprintClips() throws {
    let mesh = try DistrictDecoration.authoredMesh("idris-photo")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("idris-photo", extension: "poses"))
    let count = mesh.vertices.count, samples = 12, clips = 6, stride = count * 12
    XCTAssertEqual(data.prefix(4), Data("KVP1".utf8))
    XCTAssertEqual(data.count, 16 + clips * samples * stride)

    func displacement(clip: Int, sample: Int, otherClip: Int = 0, otherSample: Int = 0) -> Float {
      let first = 16 + (clip * samples + sample) * stride
      let second = 16 + (otherClip * samples + otherSample) * stride
      return data.withUnsafeBytes { bytes in
        (0..<count).reduce(Float.zero) { maximum, vertex in
          func point(_ start: Int) -> SIMD3<Float> {
            let x = Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: start + vertex * 12, as: Int16.self))
            let y = Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: start + vertex * 12 + 2, as: Int16.self))
            let z = Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: start + vertex * 12 + 4, as: Int16.self))
            return SIMD3(Float(x),Float(y),Float(z)) * 0.001
          }
          return max(maximum, simd_distance(point(first),point(second)))
        }
      }
    }
    XCTAssertGreaterThan(displacement(clip: 2, sample: 3), 0.025, "In-place turn should counter-rotate the body")
    XCTAssertGreaterThan(displacement(clip: 3, sample: 0), 0.08, "Welcome pose should raise the greeting arm")
    XCTAssertGreaterThan(displacement(clip: 4, sample: 3, otherClip: 1, otherSample: 3), 0.035,
                         "Run pose should differ from walk")
    XCTAssertGreaterThan(displacement(clip: 5, sample: 3, otherClip: 4, otherSample: 3), 0.025,
                         "Sprint pose should differ from run")
  }

  func testFittedShirtLagsAirflowAndSettlesWithoutDrivingLegacyGestures() {
    var cloth = CastClimate()
    let weather = QuarterWeather()
    cloth.advance(weather:weather,covered:false,dt:1/60,velocity:[5,0])
    XCTAssertGreaterThan(cloth.rigUniforms.w,0)
    XCTAssertLessThan(cloth.rigUniforms.w,simd_length(cloth.wind))
    for _ in 0..<90 { cloth.advance(weather:weather,covered:false,dt:1/60,velocity:[5,0]) }
    XCTAssertGreaterThan(cloth.rigUniforms.w,0.45)
    XCTAssertEqual(cloth.uniforms.w,0)
    for _ in 0..<120 { cloth.advance(weather:weather,covered:true,dt:1/60) }
    XCTAssertLessThan(cloth.rigUniforms.w,0.01)
  }

  func testShirtUnloadsOnReversalWithoutLosingTheSteadyLift() {
    var cloth = CastClimate()
    let weather = QuarterWeather()
    for _ in 0..<120 { cloth.advance(weather:weather,covered:true,dt:1/60,velocity:[5,0]) }
    let steady = cloth.rigUniforms.w
    XCTAssertLessThan(cloth.rigUniforms.x,0)
    var minimum = steady
    var lagged = false
    for _ in 0..<120 {
      cloth.advance(weather:weather,covered:true,dt:1/60,velocity:[-5,0])
      minimum = min(minimum,cloth.rigUniforms.w)
      if cloth.uniforms.x > 0 && cloth.rigUniforms.x < 0 { lagged = true }
    }
    XCTAssertTrue(lagged)
    XCTAssertGreaterThan(cloth.rigUniforms.x,0)
    XCTAssertGreaterThan(steady,0.5)
    XCTAssertLessThan(minimum,steady*0.1)
    XCTAssertEqual(cloth.rigUniforms.w,steady,accuracy:0.02)
    XCTAssertEqual(cloth.uniforms.w,0)
  }

  func testWindReversalTracksElapsedTimeAcrossUpdateRates() {
    func sample(_ ticks: Int) -> CastClimate {
      var actor = CastClimate()
      let weather = QuarterWeather()
      for velocity: SIMD2<Float> in [[5,0],[-5,0]] {
        for _ in 0..<ticks {
          actor.advance(weather:weather,covered:false,dt:0.2 / Float(ticks),velocity:velocity)
        }
      }
      return actor
    }
    let reference = sample(24)
    for ticks in [1,6,12] {
      let result = sample(ticks)
      XCTAssertLessThan(simd_distance(result.wind,reference.wind),0.00001)
      XCTAssertLessThan(result.wind.x,0.5)
      XCTAssertLessThan(simd_distance(result.rigUniforms,reference.rigUniforms),0.003)
    }
  }

  func testApparentWindTrailsTheMovingActorAndSettlesAtRest() {
    let weather = QuarterWeather()
    var moving = CastClimate()
    for _ in 0..<120 {
      moving.advance(weather: weather, covered: false, dt: 1/60, velocity: [5, 0])
    }
    XCTAssertLessThan(moving.wind.x, -0.5)
    XCTAssertLessThanOrEqual(simd_length(moving.wind), 1)
    for _ in 0..<120 {
      moving.advance(weather: weather, covered: false, dt: 1/60, velocity: [0, -5])
    }
    XCTAssertGreaterThan(moving.wind.y, 0.55)
    XCTAssertLessThan(abs(moving.wind.x), 0.08)
    for _ in 0..<120 { moving.advance(weather: weather, covered: true, dt: 1/60) }
    XCTAssertLessThan(simd_length(moving.wind), 0.01)
  }

  func testSustainedRainWetsAndShelterDriesClothingWhileWindChangesHeading() {
    var weather = QuarterWeather()
    var exposed = CastClimate()
    var sheltered = CastClimate()
    weather.advance(44)
    for _ in 0..<720 {
      exposed.advance(weather: weather, covered: false, dt: 1/60)
      sheltered.advance(weather: weather, covered: true, dt: 1/60)
    }
    XCTAssertGreaterThan(exposed.moisture, 0.75)
    XCTAssertLessThan(exposed.moisture, 1)
    XCTAssertEqual(sheltered.moisture, 0)
    XCTAssertLessThan(simd_length(sheltered.wind), 0.09 * simd_length(exposed.wind))
    let bearing = simd_normalize(exposed.wind)
    weather.advance(80)
    for _ in 0..<720 {
      exposed.advance(weather: weather, covered: true, dt: 1/60)
      sheltered.advance(weather: weather, covered: false, dt: 1/60)
    }
    XCTAssertLessThan(exposed.moisture, 0.44)
    XCTAssertGreaterThan(exposed.moisture, 0)
    XCTAssertLessThan(simd_dot(bearing, simd_normalize(sheltered.wind)), 0.65)
  }
}
