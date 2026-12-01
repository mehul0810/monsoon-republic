import AegisCore
import Foundation
import MonsoonAssets
import MonsoonWorld
import XCTest

@testable import MonsoonApplication

final class VarshaTeaDaylightTests: XCTestCase {
  func testBootstrapAndRegionalRoomsProduceTheSameBoundedField() throws {
    let bootstrap = try XCTUnwrap(VarshaTeaDaylight.bake(layout: DistrictLayout.loadBootstrap()))
    let regional = try XCTUnwrap(VarshaTeaDaylight.bake(layout: DistrictLayout.loadRegion()))
    XCTAssertEqual(bootstrap.minimum, [9.74, 0.04, 0.24])
    XCTAssertEqual(bootstrap.maximum, [21.76, 3.36, 10.76])
    XCTAssertEqual(bootstrap.dimensions, [24, 10, 18])
    XCTAssertEqual(bootstrap.xy.count, 24 * 10 * 18 * 4)
    XCTAssertEqual(bootstrap.z.count, 24 * 10 * 18 * 4)
    XCTAssertEqual(bootstrap.xy, regional.xy)
    XCTAssertEqual(bootstrap.z, regional.z)
    for offset in stride(from: 0, to: bootstrap.xy.count, by: 4) {
      // All three openings lie toward negative X from every interior sample.
      XCTAssertEqual(bootstrap.xy[offset], 0)
      XCTAssertEqual(bootstrap.z[offset + 2], 0)
      XCTAssertEqual(bootstrap.z[offset + 3], 0)
    }

    func field(_ x: Int, _ y: Int, _ z: Int, _ channel: Int) -> UInt8 {
      bootstrap.xy[((z * 10 + y) * 24 + x) * 4 + channel]
    }
    // At standing height the central doorway illuminates the inside edge more
    // strongly than the far wall, while the opposite normal receives no light.
    let nearDoor = field(0, 4, 11, 1)
    // Independent 320×320 per-opening rays against the authored awning mesh:
    // -X visibility at this cell is 0.7593. The unoccluded field is about 0.97.
    XCTAssertEqual(Float(nearDoor) / 255, 0.7593, accuracy: 0.02)
    let rearDoor = field(23, 4, 11, 1)
    XCTAssertGreaterThan(nearDoor, rearDoor)
    XCTAssertGreaterThan(rearDoor, 0)
    XCTAssertEqual(field(0, 4, 11, 0), 0)
    // At the near wall the glazed bay is brighter than the solid wall between
    // the bay and doorway, though it transmits less than the open doorway.
    let nearWindow = field(0, 4, 2, 1)
    let nearWall = field(0, 4, 6, 1)
    XCTAssertGreaterThan(nearWindow, nearWall)
    XCTAssertGreaterThan(nearDoor, nearWindow)
  }

  func testBundledFieldMatchesBothRegeneratedLayouts() throws {
    for layout in [try DistrictLayout.loadBootstrap(), try DistrictLayout.loadRegion()] {
      let baked = try XCTUnwrap(VarshaTeaDaylight.bake(layout: layout))
      let loaded = try XCTUnwrap(VarshaTeaDaylight.load(layout: layout))
      XCTAssertEqual(loaded.minimum, baked.minimum)
      XCTAssertEqual(loaded.maximum, baked.maximum)
      XCTAssertEqual(loaded.dimensions, baked.dimensions)
      XCTAssertEqual(loaded.xy, baked.xy)
      XCTAssertEqual(loaded.z, baked.z)
    }
  }

  func testMalformedResourceAndChangedGeometry() throws {
    let layout = try DistrictLayout.loadBootstrap()
    let url = try DistrictDecoration.quarterResource("varsha-tea-daylight", extension: "bin")
    let data = try Data(contentsOf: url)
    for bad in [Data(data.dropLast()), data + Data([0]), Data()] {
      XCTAssertThrowsError(try VarshaTeaDaylight.decode(layout: layout, data: bad))
    }
    var corrupt = data
    corrupt[100] ^= 1
    XCTAssertThrowsError(try VarshaTeaDaylight.decode(layout: layout, data: corrupt))
    // A valid checksum is insufficient if the stored rectangle is reversed.
    var reversed = data
    reversed.replaceSubrange(24..<28, with: data[32..<36])
    reversed.replaceSubrange(32..<36, with: data[24..<28])
    let checksum = reversed.dropLast(4).reduce(UInt32(2_166_136_261)) {
      ($0 ^ UInt32($1)) &* 16_777_619
    }
    for lane in 0..<4 {
      reversed[reversed.count - 4 + lane] = UInt8(truncatingIfNeeded: checksum >> (8 * lane))
    }
    XCTAssertThrowsError(try VarshaTeaDaylight.decode(layout: layout, data: reversed))
    var invalidVersion = data
    invalidVersion[8] = 2
    XCTAssertThrowsError(try VarshaTeaDaylight.decode(layout: layout, data: invalidVersion))

    let original = try XCTUnwrap(layout.interiors[DistrictLayout.bootstrapRoomIndex])
    let changed = try XCTUnwrap(
      StreetInterior(bounds: original.bounds, doorCenter: 6.8, doorWidth: 2.4))
    let changedLayout = StreetLayout(
      footprint: layout.footprint, buildings: layout.buildings, playerStart: layout.playerStart,
      carStart: layout.carStart, goal: layout.goal,
      interiors: [DistrictLayout.bootstrapRoomIndex: changed])
    let fallback = try XCTUnwrap(VarshaTeaDaylight.decode(layout: changedLayout, data: data))
    let expected = try XCTUnwrap(VarshaTeaDaylight.bake(layout: changedLayout))
    XCTAssertEqual(fallback.xy, expected.xy)
    XCTAssertEqual(fallback.z, expected.z)
    let canonical = try XCTUnwrap(VarshaTeaDaylight.bake(layout: layout))
    XCTAssertNotEqual(fallback.xy, canonical.xy)
  }

  func testCaptureCanonicalField() throws {
    guard ProcessInfo.processInfo.environment["VARSHA_TEA_DAYLIGHT_CAPTURE"] == "1" else {
      throw XCTSkip("Opt-in authoring capture")
    }
    let layout = try DistrictLayout.loadBootstrap()
    let field = try XCTUnwrap(VarshaTeaDaylight.bake(layout: layout))
    let bytes = try XCTUnwrap(VarshaTeaDaylight.encoded(layout: layout, field: field))
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
    try bytes.write(
      to: root.appendingPathComponent("Assets/District/varsha-tea-daylight.bin"), options: .atomic)
  }

  func testMissingRoomDisablesTheField() throws {
    let layout = try DistrictLayout.loadBootstrap()
    let noInterior = StreetLayout(
      footprint: layout.footprint, buildings: layout.buildings,
      playerStart: layout.playerStart, carStart: layout.carStart, goal: layout.goal)
    XCTAssertNil(VarshaTeaDaylight.bake(layout: noInterior))
    XCTAssertNil(try VarshaTeaDaylight.load(layout: noInterior))
  }
}
