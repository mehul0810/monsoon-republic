import AegisCore
import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
import XCTest
@testable import MonsoonApplication

final class KavyaHomePlayerTests: XCTestCase {
  private let names = ["idle", "walk", "jog", "run", "sprint", "back", "left", "right",
                       "crouch", "squat", "jump", "pushDoor", "pullDoor", "reach", "washHands"]

  private func pack() -> Data {
    var bytes = Data("KAVYAH01".utf8)
    func u16(_ value: UInt16) {
      bytes.append(UInt8(truncatingIfNeeded: value))
      bytes.append(UInt8(truncatingIfNeeded: value >> 8))
    }
    func u32(_ value: UInt32) {
      u16(UInt16(truncatingIfNeeded: value))
      u16(UInt16(truncatingIfNeeded: value >> 16))
    }
    u32(3); u32(3); u32(UInt32(names.count))
    for _ in 0..<3 { u32(Float(0.5).bitPattern); u32(Float(0.4).bitPattern); u32(Float(0.3).bitPattern) }
    u16(0); u16(1); u16(2)
    for (clip, name) in names.enumerated() {
      let nameBytes = Array(name.utf8)
      bytes.append(contentsOf: nameBytes)
      bytes.append(contentsOf: repeatElement(0, count: 16 - nameBytes.count))
      u32(2); u32(Float(2).bitPattern)
      for frame in 0..<2 {
        for _ in 0..<3 {
          u16(UInt16(1000 + clip * 10 + frame * 1000))
          u16(0); u16(0); u16(0); u16(32767); u16(0)
        }
      }
    }
    return bytes
  }

  func testInterpolatesSelectedClipAndClampsOneShot() throws {
    let player = try KavyaHomePlayer(data: pack())
    XCTAssertEqual(player.indices, [0,1,2])
    XCTAssertEqual(player.vertices(clip: "walk", time: 0).first?.p.x ?? 0, 1.01, accuracy: 0.0001)
    XCTAssertEqual(player.vertices(clip: "walk", time: 1).first?.p.x ?? 0, 1.51, accuracy: 0.0001)
    let sample = try XCTUnwrap(player.sample(clip: "walk", time: 1))
    XCTAssertEqual(sample.firstOffset, 0)
    XCTAssertEqual(sample.secondOffset, 3 * 12)
    XCTAssertEqual(sample.blend, 0.5, accuracy: 0.0001)
    XCTAssertEqual(player.vertices(clip: "walk", time: 2).first?.p.x ?? 0, 1.01, accuracy: 0.0001)
    XCTAssertEqual(player.vertices(clip: "reach", time: 20).first?.p.x ?? 0, 2.13, accuracy: 0.0001)
    XCTAssertEqual(player.vertices(clip: "missing", time: 0).first?.p.x ?? 0, 1, accuracy: 0.0001)
    XCTAssertEqual(player.vertices(clip: "walk", time: .nan).first?.p.x ?? 0, 1.01, accuracy: 0.0001)
    var uploaded = player
    uploaded.discardUploadData()
    XCTAssertEqual(uploaded.vertexCount, 3)
    XCTAssertEqual(uploaded.indexCount, 3)
    XCTAssertEqual(uploaded.sample(clip: "walk", time: 1)?.secondOffset, 36)
    XCTAssertTrue(uploaded.vertices(clip: "walk", time: 1).isEmpty)
    XCTAssertNil(uploaded.withClipBytes("walk") { $0.count })
  }

  func testRejectsTruncatedOversizedAndInvalidData() {
    let original = pack()
    XCTAssertThrowsError(try KavyaHomePlayer(data: original.dropLast()))
    var oversized = original
    oversized.replaceSubrange(8..<12, with: [0xff,0xff,0xff,0x7f])
    XCTAssertThrowsError(try KavyaHomePlayer(data: oversized))
    var invalidIndex = original
    invalidIndex.replaceSubrange(56..<58, with: [3,0])
    XCTAssertThrowsError(try KavyaHomePlayer(data: invalidIndex))
    var invalidColor = original
    invalidColor.replaceSubrange(20..<24, with: [0,0,0xc0,0x7f])
    XCTAssertThrowsError(try KavyaHomePlayer(data: invalidColor))
    var duplicateClip = original
    duplicateClip.replaceSubrange(62..<78, with: Array("walk".utf8) + [UInt8](repeating: 0, count: 12))
    XCTAssertThrowsError(try KavyaHomePlayer(data: duplicateClip))
    var invalidDuration = original
    invalidDuration.replaceSubrange(82..<86, with: [0,0,0,0])
    XCTAssertThrowsError(try KavyaHomePlayer(data: invalidDuration))
    var trailing = original
    trailing.append(0)
    XCTAssertThrowsError(try KavyaHomePlayer(data: trailing))
  }

  func testHomePackSelectionAndLegacyFallback() throws {
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "Requires a Metal GPU")
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("kavya-home.bin")
    func draw(_ renderer: QuarterPlayRenderer, layout: StreetLayout) throws {
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 64, height: 64, mipmapped: false)
      descriptor.usage = .renderTarget
      let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(QuarterSession(layout, phoneAvailable: false, experimentalPhysics: false), into: target, command: command)
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed, command.error?.localizedDescription ?? "Metal command incomplete")
    }
    let home = KavyaBungalow.layout
    let legacy = try QuarterPlayRenderer(layout: home, art: DistrictDecoration.roomAwning(), appearance: QuarterAppearance(),
                                         occluders: .empty, homePackDirectory: directory)
    try draw(legacy, layout: home)
    XCTAssertNil(legacy.sampledHomeClip)
    try pack().write(to: file)
    let animated = try QuarterPlayRenderer(layout: home, art: DistrictDecoration.roomAwning(), appearance: QuarterAppearance(),
                                           occluders: .empty, homePackDirectory: directory)
    try draw(animated, layout: home)
    XCTAssertEqual(animated.sampledHomeClip, "idle")
    try Data("invalid".utf8).write(to: file)
    XCTAssertThrowsError(try QuarterPlayRenderer(layout: home, art: DistrictDecoration.roomAwning(), appearance: QuarterAppearance(),
                                                 occluders: .empty, homePackDirectory: directory))
    let district = try DistrictLayout.loadQuarter()
    let normal = try QuarterPlayRenderer(layout: district, art: DistrictDecoration.quarterArt(), appearance: QuarterAppearance(),
                                         occluders: .empty, homePackDirectory: directory)
    try draw(normal, layout: district)
    XCTAssertNil(normal.sampledHomeClip)
  }
}
