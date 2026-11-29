import Foundation
import ImageIO
@testable import MonsoonApplication
import XCTest

final class SmokeFrameExportTests: XCTestCase {
    func testFreshDirectoryAndNoOverwrite() throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: parent) }

        let directory = parent.appendingPathComponent("frames", isDirectory: true)
        let exporter = try SmokeFrameExport(path: directory.path)
        XCTAssertThrowsError(try SmokeFrameExport(path: directory.path))
        XCTAssertThrowsError(try SmokeFrameExport(path: parent.appendingPathComponent("missing/frames").path))
        XCTAssertThrowsError(try SmokeFrameExport(path: ""))
        let existingFile = parent.appendingPathComponent("file")
        try Data("keep".utf8).write(to: existingFile)
        XCTAssertThrowsError(try SmokeFrameExport(path: existingFile.path))
        let link = parent.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: directory)
        XCTAssertThrowsError(try SmokeFrameExport(path: link.path))
        XCTAssertEqual(try Data(contentsOf: existingFile), Data("keep".utf8))

        try exporter.write([0xffff0000, 0xff00ff00], width: 2, height: 1, name: "street.png")
        let imageURL = directory.appendingPathComponent("street.png")
        let original = try Data(contentsOf: imageURL)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(original as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 2)
        XCTAssertEqual(image.height, 1)
        XCTAssertThrowsError(try exporter.write([0xff0000ff, 0xffffffff], width: 2, height: 1, name: "street.png"))
        XCTAssertEqual(try Data(contentsOf: imageURL), original)
    }
}
