import Foundation
import XCTest
@testable import MonsoonAssets

final class LocalKavyaResourceTests: XCTestCase {
    func testOnlyDeclaredKavyaFilesComeFromTheLocalPack() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let names = [
            ("kavya-photo.mesh", "json"), ("kavya-photo-face.mesh", "json"),
            ("kavya-photo-outfit.mesh", "json"), ("kavya-photo-shoes.mesh", "json"), ("kavya-photo-groom.mesh", "json"),
            ("kavya-photo", "poses"),
            ("kavya-photo", "feet"), ("kavya-photo", "look"),
            ("kavya-photo", "greet"), ("kavya-photo", "phone"),
            ("kavya-photo-body-base", "rgba"), ("kavya-photo-body-normal", "rgba"),
            ("kavya-photo-body-roughness", "rgba"), ("kavya-photo-head-base", "rgba"),
            ("kavya-photo-head-normal", "rgba"), ("kavya-photo-head-roughness", "rgba"),
            ("kavya-photo-skin-detail", "rgba")
        ]
        for (name, ext) in names {
            let file = directory.appendingPathComponent("\(name).\(ext)")
            try Data([1]).write(to: file)
            XCTAssertEqual(try DistrictDecoration.quarterResource(name, extension: ext, localPack: directory), file)
        }

        let extra = directory.appendingPathComponent("kavya-photo-private.json")
        try Data([1]).write(to: extra)
        XCTAssertThrowsError(try DistrictDecoration.quarterResource("kavya-photo-private", extension: "json", localPack: directory))
        let shader = try DistrictDecoration.quarterResource("Quarter", extension: "metal", localPack: directory)
        XCTAssertNotEqual(shader.deletingLastPathComponent(), directory)
    }

    func testTraversalMissingFilesAndSymlinksAreRejected() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for name in ["../kavya-photo", "kavya-photo/../other", "kavya-photo\\other", ".."] {
            XCTAssertThrowsError(try DistrictDecoration.quarterResource(name, extension: "poses", localPack: directory))
        }
        for ext in ["../poses", "poses/../x", "poses\\other", ".."] {
            XCTAssertThrowsError(try DistrictDecoration.quarterResource("kavya-photo", extension: ext, localPack: directory))
        }
        XCTAssertThrowsError(try DistrictDecoration.quarterResource("kavya-photo", extension: "poses", localPack: directory))
        let external = directory.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: external)
        defer { try? FileManager.default.removeItem(at: external) }
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("kavya-photo.poses"), withDestinationURL: external)
        XCTAssertThrowsError(try DistrictDecoration.quarterResource("kavya-photo", extension: "poses", localPack: directory))
    }
}
