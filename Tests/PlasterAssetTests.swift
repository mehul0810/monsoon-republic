import CryptoKit
import Foundation
import XCTest
@testable import MonsoonPlaster
@testable import MonsoonApplication

final class PlasterAssetTests: XCTestCase {
    func testBundledMapsAndRoomMaterial() throws {
        let maps = try PlasterAsset.load()
        XCTAssertEqual(maps.base.width, 256)
        XCTAssertEqual(maps.material.height, 256)
        XCTAssertEqual(maps.base.rgba.count, 256 * 256 * 4)
        XCTAssertEqual(maps.material.rgba.count, 256 * 256 * 4)
        func sha(_ bytes: [UInt8]) -> String { SHA256.hash(data: Data(bytes)).map { String(format: "%02x", $0) }.joined() }
        XCTAssertEqual(sha(maps.base.rgba), "5be3857d4fa683332d4767aaae26d0b5841670688b99e4fcac75c3b285160035")
        XCTAssertEqual(sha(maps.material.rgba), "9bac7d230c78713b71501181cdb7c2c3faa876ec259ad80cd26ed60951af6fa4")
        let frontage = try PlasterFrontage.load()
        XCTAssertEqual(frontage.buildingIndex, 4)
        XCTAssertEqual(frontage.metersPerTile, 2)
        XCTAssertEqual(frontage.baseColor, maps.base)
        XCTAssertEqual(frontage.metallicRoughnessMap, maps.material)
    }

    func testMissingAndInvalidMapsFailClearly() throws {
        XCTAssertThrowsError(try PlasterAsset.load(baseURL: nil, materialURL: nil)) {
            XCTAssertTrue($0.localizedDescription.contains("missing bundled base color"))
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Art/Materials/worn-exterior-plaster")
        let base = root.appendingPathComponent("base-color-srgb.png")
        let linear = root.appendingPathComponent("metallic-roughness-linear.png")
        XCTAssertThrowsError(try PlasterAsset.load(baseURL: base, materialURL: nil)) {
            XCTAssertTrue($0.localizedDescription.contains("missing bundled metallic-roughness"))
        }
        XCTAssertThrowsError(try PlasterAsset.load(baseURL: linear, materialURL: base)) {
            XCTAssertTrue($0.localizedDescription.contains("invalid base color"))
        }
        let invalid = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("invalid".utf8).write(to: invalid)
        defer { try? FileManager.default.removeItem(at: invalid) }
        XCTAssertThrowsError(try PlasterAsset.load(baseURL: base, materialURL: invalid)) {
            XCTAssertTrue($0.localizedDescription.contains("invalid metallic-roughness"))
        }
        XCTAssertThrowsError(try PlasterAsset.load(baseURL: invalid, materialURL: nil)) {
            XCTAssertTrue($0.localizedDescription.contains("invalid base color"))
        }
    }
}
