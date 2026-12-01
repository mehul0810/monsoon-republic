import Foundation
import XCTest
@testable import MonsoonApplication

final class LocalKavyaSkinLimitsTests: XCTestCase {
    private func fixture(magic: String, count: Int, fixed: Int, stride: Int) -> Data {
        var data = Data(magic.utf8)
        var littleEndianCount = UInt32(count).littleEndian
        withUnsafeBytes(of: &littleEndianCount) { data.append(contentsOf: $0) }
        data.append(Data(repeating: 0, count: fixed - data.count + count * stride))
        return data
    }

    func testLargerSkinAndFootFilesRequireExplicitBoundedOptIn() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for count in [4097, 16384] {
            let phoneURL = directory.appendingPathComponent("phone")
            let greetingURL = directory.appendingPathComponent("greeting")
            let feetURL = directory.appendingPathComponent("feet")
            try fixture(magic: "PHN1", count: count, fixed: 56, stride: 3).write(to: phoneURL)
            try fixture(magic: "GRT1", count: count, fixed: 40, stride: 2).write(to: greetingURL)
            var feet = fixture(magic: "KFC2", count: count, fixed: 16, stride: 8)
            feet[12] = 8
            try feet.write(to: feetURL)

            XCTAssertNil(try PhotoPhoneSkin.read(from: phoneURL, vertexCount: count))
            XCTAssertNotNil(try PhotoPhoneSkin.read(from: phoneURL, vertexCount: count, maximumVertices: 16384))
            XCTAssertNil(try PhotoGreetingSkin.read(from: greetingURL, vertexCount: count))
            XCTAssertNotNil(try PhotoGreetingSkin.read(from: greetingURL, vertexCount: count, maximumVertices: 16384))
            XCTAssertNil(try QuarterFootContact.read(from: feetURL, vertices: count, hasSamples: false))
            XCTAssertNotNil(try QuarterFootContact.read(from: feetURL, vertices: count, hasSamples: false, maximumVertices: 16384))
            XCTAssertNil(QuarterFootContact(data: feet, vertices: count, hasSamples: false))
            XCTAssertNotNil(QuarterFootContact(data: feet, vertices: count, hasSamples: false, maximumVertices: 16384))

            XCTAssertNil(try PhotoPhoneSkin.read(from: phoneURL, vertexCount: count, maximumVertices: 16385))
            XCTAssertNil(try PhotoGreetingSkin.read(from: greetingURL, vertexCount: count, maximumVertices: 16385))
            XCTAssertNil(try QuarterFootContact.read(from: feetURL, vertices: count, hasSamples: false, maximumVertices: 16385))
            XCTAssertNil(QuarterFootContact(data: feet, vertices: count, hasSamples: false, maximumVertices: 16385))
        }
    }
}
