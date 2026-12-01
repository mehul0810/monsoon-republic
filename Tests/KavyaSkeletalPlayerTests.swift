import AegisCore

import AegisAssets
import Foundation
import XCTest
import simd
@testable import MonsoonApplication

final class KavyaSkeletalPlayerTests: XCTestCase {
  private func fixture() throws -> (Data, SceneMesh) {
    let mesh: [String: Any] = [
      "version": 3,
      "vertices": [[0,0,0,0,0,1,0,0], [1,0,0,0,0,1,0,0], [0,1,0,0,0,1,0,0]],
      "indices": [0,1,2], "linearColor": [1,1,1],
      "metallicRoughness": ["metallic": 0, "roughness": 0.8]
    ]
    let bytes = try JSONSerialization.data(withJSONObject: mesh)
    let transform: [Float] = [0,0,0,0,0,0,1,1,1,1]
    var end = transform
    end[0] = 0.2
    let pack: [String: Any] = [
      "version": 1, "skeletonID": 5401, "mesh": bytes.base64EncodedString(),
      "joints": [["id": 0, "parent": NSNull(), "rest": transform],
                 ["id": 1, "parent": 0, "rest": transform]],
      "influences": Array(repeating: ["joints": [0,0,0,0], "weights": [1,0,0,0]], count: 3),
      "clip": ["duration": 4, "tracks": [
        ["joint": 1, "keys": [["time": 0, "local": transform], ["time": 4, "local": end]]]
      ]]
    ]
    let data = try JSONSerialization.data(withJSONObject: pack)
    return (data, try SkinnedMeshPack.decode(data).binding.mesh)
  }

  func testFivePacksLoadAndMismatchedTopologyIsRejected() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let (data, mesh) = try fixture()
    for stem in KavyaSkeletalPlayer.stems {
      try data.write(to: directory.appendingPathComponent(stem + ".rig.json"))
    }
    let player = try KavyaSkeletalPlayer(directory: directory, meshes: Array(repeating: mesh, count: 5))
    XCTAssertEqual(player.influences.count, 15)
    XCTAssertEqual(try XCTUnwrap(player.transforms(time: 0, cycle: 0, stride: 0, crouch: 0, phone: 1)).phone.columns.3.x, 0.2, accuracy: 0.0001)
    var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    raw["skeletonID"] = 123
    try JSONSerialization.data(withJSONObject: raw).write(
      to: directory.appendingPathComponent(KavyaSkeletalPlayer.stems[1] + ".rig.json"))
    XCTAssertThrowsError(try KavyaSkeletalPlayer(directory: directory, meshes: Array(repeating: mesh, count: 5)))

    var altered = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let encoded = try XCTUnwrap(altered["mesh"] as? String)
    let decoded = try XCTUnwrap(Data(base64Encoded: encoded))
    var geometry = try XCTUnwrap(JSONSerialization.jsonObject(with: decoded) as? [String: Any])
    geometry["indices"] = [0, 2, 1]
    altered["mesh"] = try JSONSerialization.data(withJSONObject: geometry).base64EncodedString()
    try JSONSerialization.data(withJSONObject: altered).write(
      to: directory.appendingPathComponent(KavyaSkeletalPlayer.stems[1] + ".rig.json"))
    XCTAssertThrowsError(try KavyaSkeletalPlayer(directory: directory, meshes: Array(repeating: mesh, count: 5)))
  }

  func testPhoneSocketMapsTheDonorBasisAndStagesReveal() throws {
    XCTAssertNil(KavyaSkeletalPlayer.phoneTransform(socket: matrix_identity_float4x4, weight: 0.55))
    let full = try XCTUnwrap(KavyaSkeletalPlayer.phoneTransform(socket: matrix_identity_float4x4, weight: 1))
    let center = full * SIMD4<Float>(PhoneProp.center, 1)
    let across = full * SIMD4<Float>(PhoneProp.center + PhoneProp.across, 1) - center
    let length = full * SIMD4<Float>(PhoneProp.center + PhoneProp.lengthwise, 1) - center
    let facing = full * SIMD4<Float>(PhoneProp.center + PhoneProp.facing, 1) - center
    XCTAssertLessThan(simd_length(SIMD3(center.x, center.y, center.z)), 0.0001)
    XCTAssertLessThan(simd_length(SIMD3(across.x, across.y, across.z) - SIMD3<Float>(1, 0, 0)), 0.0001)
    XCTAssertLessThan(simd_length(SIMD3(length.x, length.y, length.z) - SIMD3<Float>(0, 1, 0)), 0.0001)
    XCTAssertLessThan(simd_length(SIMD3(facing.x, facing.y, facing.z) - SIMD3<Float>(0, 0, 1)), 0.0001)
    let half = try XCTUnwrap(KavyaSkeletalPlayer.phoneTransform(socket: matrix_identity_float4x4, weight: 0.65))
    let halfAcross = half * SIMD4<Float>(PhoneProp.across, 0)
    XCTAssertEqual(simd_length(SIMD3(halfAcross.x, halfAcross.y, halfAcross.z)), 0.5, accuracy: 0.0001)
  }

  func testUnsupportedActionsSelectExistingAnimation() {
    func supported(_ pace: Float = 0, _ seat: Float = 0, _ greet: Float = 0,
                   _ tea: Float = 0, _ jump: Float = 0, _ leg: Float = 0, _ squat: Float = 0) -> Bool {
      KavyaSkeletalPlayer.supported(stridePace: pace, seated: seat, gesture: greet,
                                    tea: tea, jump: jump, legPose: leg, squat: squat)
    }
    XCTAssertTrue(supported())
    XCTAssertFalse(supported(1))
    XCTAssertFalse(supported(0, 1))
    XCTAssertFalse(supported(0, 0, 1))
    XCTAssertFalse(supported(0, 0, 0, 1))
    XCTAssertFalse(supported(0, 0, 0, 0, 1))
    XCTAssertFalse(supported(0, 0, 0, 0, 0, 1))
    XCTAssertFalse(supported(0, 0, 0, 0, 0, 0, 1))
  }
}
