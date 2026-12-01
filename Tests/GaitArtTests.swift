import Foundation
import MonsoonAssets
import XCTest
import simd

final class GaitArtTests: XCTestCase {
  func testFingerShapesVarySmoothlyThroughEachGaitOnBothHands() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    let count = mesh.vertices.count
    XCTAssertEqual(data.count, 16 + 12 * 12 * count * 12)
    guard data.count == 16 + 12 * 12 * count * 12 else { return }
    // These surface vertices belong to three distinct distal finger tracks and
    // a palm landmark on each side of the reduced V14 mesh. Distances between
    // them cancel rigid wrist, elbow and shoulder movement.
    // V14's left hand is on positive model X, matching the two observation cameras.
    let hands = [("right", 440, [316, 269, 252]), ("left", 1277, [1160, 1122, 1106])]
    XCTAssertGreaterThan(count, 1277)
    guard count > 1277 else { return }
    func position(_ clip: Int, _ frame: Int, _ index: Int) -> SIMD3<Float> {
      let offset = 16 + 12 * ((clip * 12 + frame) * count + index)
      return data.withUnsafeBytes { bytes in
        SIMD3(Float(bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)),
              Float(bytes.loadUnaligned(fromByteOffset: offset + 2, as: Int16.self)),
              Float(bytes.loadUnaligned(fromByteOffset: offset + 4, as: Int16.self))) / 1000
      }
    }
    for (pace, clip) in [("walk", 1), ("run", 10), ("sprint", 2)] {
      for (side, palm, tips) in hands {
        let sign: Float = side == "left" ? 1 : -1
        XCTAssertTrue(([palm] + tips).allSatisfy { mesh.vertices[$0].position.x * sign > 0.15 }, side)
        var activeDigits = 0
        var spans: [Float] = []
        for tip in tips {
          let distances = (0..<12).map { frame in
            simd_distance(position(clip, frame, palm), position(clip, frame, tip))
          }
          let span = distances.max()! - distances.min()!
          spans.append(span * 1000)
          if span > 0.0025 { activeDigits += 1 }
          XCTAssertGreaterThan(distances.min()!, 0.045, "\(pace), \(side), vertex \(tip)")
          XCTAssertLessThan(distances.max()!, 0.15, "\(pace), \(side), vertex \(tip)")
          let otherSteps = (0..<11).map { abs(distances[$0 + 1] - distances[$0]) }
          let wrap = abs(distances[0] - distances[11])
          XCTAssertLessThanOrEqual(wrap, otherSteps.max()! + 0.002, "\(pace), \(side), vertex \(tip)")
          XCTAssertLessThan(otherSteps.max()!, 0.015, "\(pace), \(side), vertex \(tip)")
        }
        print("Finger motion \(pace) \(side) palm-to-tip spans mm: \(spans)")
        XCTAssertGreaterThanOrEqual(activeDigits, 2, "\(pace), \(side) needs changing finger shape")
      }
    }
  }

  func testSpineMovesInBothDirectionsWithoutExcessiveLean() throws {
    let url = try DistrictDecoration.quarterResource("kavya", extension: "look")
    let data = try Data(contentsOf: url)
    XCTAssertEqual(data.count, 16 + 144 * 18)
    guard data.count == 16 + 144 * 18 else { return }
    XCTAssertEqual(data.prefix(4), Data("KLA2".utf8))
    data.withUnsafeBytes { bytes in
      XCTAssertEqual(bytes.loadUnaligned(fromByteOffset: 4, as: UInt32.self), 144)
      XCTAssertEqual(bytes.loadUnaligned(fromByteOffset: 8, as: UInt32.self), 3)
      XCTAssertEqual(bytes.loadUnaligned(fromByteOffset: 12, as: UInt32.self), 6)
      for frame in 0..<144 {
        let offset = 16 + frame * 18
        let neckY = bytes.loadUnaligned(fromByteOffset: offset + 8, as: Int16.self)
        let headY = bytes.loadUnaligned(fromByteOffset: offset + 14, as: Int16.self)
        XCTAssertTrue((80...120).contains(Int(headY) - Int(neckY)), "frame \(frame)")
      }
    }
    for (name, clip) in [("walk", 1), ("run", 10), ("sprint", 2), ("crouch walk", 4)] {
      var sideways: [Float] = [], forward: [Float] = []
      for frame in 0..<12 {
        let offset = 16 + (clip * 12 + frame) * 18
        let (lumbar, neck): (SIMD3<Float>, SIMD3<Float>) = data.withUnsafeBytes { bytes in
          func point(_ start: Int) -> SIMD3<Float> {
            SIMD3(Float(bytes.loadUnaligned(fromByteOffset: start, as: Int16.self)),
                  Float(bytes.loadUnaligned(fromByteOffset: start + 2, as: Int16.self)),
                  Float(bytes.loadUnaligned(fromByteOffset: start + 4, as: Int16.self))) / 1000
          }
          return (point(offset), point(offset + 6))
        }
        sideways.append(neck.x - lumbar.x)
        forward.append(neck.z - lumbar.z)
      }
      XCTAssertLessThan(sideways.min()!, -0.008, name)
      XCTAssertGreaterThan(sideways.max()!, 0.008, name)
      XCTAssertLessThan(sideways.max()! - sideways.min()!, 0.09, name)
      XCTAssertGreaterThan(forward.max()! - forward.min()!, 0.018, name)
      XCTAssertLessThan(forward.max()! - forward.min()!, 0.06, name)
    }
  }

  func testArmsCounterTheLegsAndElbowsFlexThroughTheGaits() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    let count = mesh.vertices.count
    XCTAssertEqual(data.count, 16 + 12 * 12 * count * 12)
    guard data.count == 16 + 12 * 12 * count * 12 else { return }

    func position(_ clip: Int, _ frame: Int, _ index: Int) -> SIMD3<Float> {
      let offset = 16 + 12 * ((clip * 12 + frame) * count + index)
      return data.withUnsafeBytes { bytes in
        SIMD3(
          Float(bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)),
          Float(bytes.loadUnaligned(fromByteOffset: offset + 2, as: Int16.self)),
          Float(bytes.loadUnaligned(fromByteOffset: offset + 4, as: Int16.self))) / 1000
      }
    }
    for (name, clip) in [("walk", 1), ("run", 10), ("sprint", 2), ("crouch walk", 4)] {
      for side: Float in [-1, 1] {
        let bands = [1.28 as Float, 1.09, 0.92].map { height in
          mesh.vertices.indices.filter {
            let point = mesh.vertices[$0].position
            return (0.135...0.23).contains(side * point.x) && abs(point.y - height) < 0.015
          }
        }
        let boot = mesh.vertices.indices.filter {
          let point = mesh.vertices[$0].position
          return (0.06...0.25).contains(side * point.x) && point.y < 0.04
        }
        XCTAssertTrue(bands.allSatisfy { !$0.isEmpty } && !boot.isEmpty)
        guard bands.allSatisfy({ !$0.isEmpty }), !boot.isEmpty else { continue }
        func center(_ frame: Int, _ indices: [Int]) -> SIMD3<Float> {
          indices.reduce(.zero) { $0 + position(clip, frame, $1) } / Float(indices.count)
        }
        var arm: [Float] = [], foot: [Float] = [], bend: [Float] = []
        for frame in 0..<12 {
          let shoulder = center(frame, bands[0])
          let elbow = center(frame, bands[1])
          let wrist = center(frame, bands[2])
          arm.append(wrist.z - shoulder.z)
          foot.append(center(frame, boot).z)
          let upper = simd_normalize(elbow - shoulder)
          let lower = simd_normalize(wrist - elbow)
          bend.append(acos(max(-1, min(1, simd_dot(upper, lower)))))
        }
        let armMean = arm.reduce(0, +) / 12
        let footMean = foot.reduce(0, +) / 12
        let covariance = zip(arm, foot).reduce(Float.zero) {
          $0 + ($1.0 - armMean) * ($1.1 - footMean)
        }
        let armVariance = arm.reduce(Float.zero) { $0 + pow($1 - armMean, 2) }
        let footVariance = foot.reduce(Float.zero) { $0 + pow($1 - footMean, 2) }
        let correlation = covariance / sqrt(armVariance * footVariance)
        XCTAssertLessThan(correlation, -0.78, "\(name), side \(side)")
        XCTAssertGreaterThan(bend.max()! - bend.min()!, 0.40, "\(name), side \(side)")
      }
    }
  }

  func testRelaxedFingerTracksStayDistinctAtRestAndSprint() throws {
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    let count = mesh.vertices.count
    XCTAssertEqual(data.count, 16 + 12 * 12 * count * 12)
    guard data.count == 16 + 12 * 12 * count * 12 else { return }
    let tracks: [Float] = [-0.063, -0.040, -0.013, 0.017]
    let fingers = tracks.map { track in
      mesh.vertices.indices.filter {
        let v = mesh.vertices[$0].position
        return (0.16...0.23).contains(-v.x) && (0.69...0.74).contains(v.y)
          && abs(v.z - track) < 0.007
      }
    }
    XCTAssertTrue(fingers.allSatisfy { $0.count >= 4 })
    guard fingers.allSatisfy({ $0.count >= 4 }) else { return }
    func center(_ clip: Int, _ frame: Int, _ indices: [Int]) -> SIMD3<Float> {
      let sum = indices.reduce(SIMD3<Float>.zero) { total, index in
        let offset = 16 + 12 * ((clip * 12 + frame) * count + index)
        let point: SIMD3<Float> = data.withUnsafeBytes { bytes in
          SIMD3(
            Float(bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)),
            Float(bytes.loadUnaligned(fromByteOffset: offset + 2, as: Int16.self)),
            Float(bytes.loadUnaligned(fromByteOffset: offset + 4, as: Int16.self))) / 1000
        }
        return total + point
      }
      return sum / Float(indices.count)
    }
    for (clip, lower, upper) in [(0, 0.076 as Float, 0.082 as Float),
                                 (1, 0.073, 0.080), (10, 0.064, 0.072), (2, 0.062, 0.069)] {
      for frame in 0..<12 {
        let spacing = simd_distance(center(clip, frame, fingers[0]), center(clip, frame, fingers[3]))
        XCTAssertTrue((lower...upper).contains(spacing), "clip \(clip), frame \(frame): \(spacing)")
        for index in 0..<3 {
          XCTAssertGreaterThan(simd_distance(center(clip, frame, fingers[index]),
                                             center(clip, frame, fingers[index + 1])), 0.012)
        }
      }
    }
  }
}
