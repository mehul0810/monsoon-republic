import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class QuarterReflectionTests: XCTestCase {
    func testMirroredCaptureChangesOnlyTheWetRoadInTheSpawnView() throws {
        try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "Requires a Metal GPU")
        let layout = try DistrictLayout.loadQuarter()
        let renderer = try QuarterPlayRenderer(
            layout: layout, art: DistrictDecoration.quarterArt(), appearance: QuarterAppearance(),
            occluders: DistrictDecoration.roomAwningCameraOccluders(for: DistrictDecoration.roomAwning())
        )
        let width = 512
        let height = 288
        func target(_ width: Int, _ height: Int) throws -> any MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false
            )
            descriptor.storageMode = .shared
            descriptor.usage = .renderTarget
            return try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        }
        let output = try target(width, height)

        func sample(_ state: QuarterSession, into image: any MTLTexture,
                    mode: QuarterPlayRenderer.RoadReflectionMode, expected: Bool) throws -> [UInt32] {
            let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
            XCTAssertEqual(try renderer.encode(state, into: image, command: command, roadReflectionMode: mode),
                           expected)
            command.commit()
            command.waitUntilCompleted()
            XCTAssertEqual(command.status, .completed)
            var pixels = [UInt32](repeating: 0, count: image.width * image.height)
            pixels.withUnsafeMutableBytes {
                image.getBytes($0.baseAddress!, bytesPerRow: image.width * 4,
                               from: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0)
            }
            return pixels
        }

        func differsBeyondRounding(_ a: UInt32, _ b: UInt32) -> Bool {
            a >> 24 != b >> 24 || (0..<3).contains { lane in
                let shift = lane * 8
                return abs(Int((a >> shift) & 255) - Int((b >> shift) & 255)) > 1
            }
        }

        func assertMatches(_ reference: [UInt32], _ image: [UInt32], line: UInt = #line) {
            // Repeated dry Metal readbacks differed by one sRGB code in two pixels.
            let drift = reference.indices.filter { reference[$0] != image[$0] }
            XCTAssertLessThanOrEqual(drift.count, reference.count / 10_000, line: line)
            XCTAssertFalse(drift.contains { differsBeyondRounding(reference[$0], image[$0]) }, line: line)
        }

        var state = QuarterSession(layout)
        let dry = try sample(state, into: output, mode: .bounded, expected: false)
        assertMatches(dry, try sample(state, into: output, mode: .disabled, expected: false))

        // Bare asphalt in the lower left of the fixed spawn view, clear of lane paint,
        // shadows and feet. A missing scan previously rendered this patch almost flat.
        let roadX = (width * 15 / 100)..<(width * 34 / 100)
        let roadY = (height * 81 / 100)..<(height * 96 / 100)
        var adjacentDelta = 0
        for y in roadY {
            for x in roadX {
                let i = y * width + x
                let green = Int((dry[i] >> 8) & 255)
                adjacentDelta += abs(green - Int((dry[i + 1] >> 8) & 255))
            }
        }
        XCTAssertGreaterThan(Double(adjacentDelta) / Double(roadX.count * roadY.count), 1.45)

        state.weather.advance(60)
        let wet = try sample(state, into: output, mode: .bounded, expected: true)
        let wetControl = try sample(state, into: output, mode: .disabled, expected: false)
        let upperBand = width * (height / 3)
        XCTAssertTrue(wet.prefix(upperBand).elementsEqual(wetControl.prefix(upperBand)))
        XCTAssertGreaterThan(
            wet.indices.count { differsBeyondRounding(wet[$0], wetControl[$0]) }, width * height / 100
        )
        assertMatches(wet, try sample(state, into: output, mode: .fullFrame, expected: true))
        let wide = try target(784, 512)
        for turn: Float in [-1.12, 1.12] {
            var turned = state
            turned.look(dx: turn / 0.0028, dy: turn * 25)
            let bounded = try sample(turned, into: wide, mode: .bounded, expected: true)
            assertMatches(bounded, try sample(turned, into: wide, mode: .fullFrame, expected: true))
        }

        state.weather.advance(48)
        XCTAssertEqual(state.weather.rain, 0)
        _ = try sample(state, into: output, mode: .bounded, expected: true)
        state.weather.advance(69)
        XCTAssertEqual(state.weather.wetness, 0)
        XCTAssertEqual(state.weather.cover, 0)
        assertMatches(dry, try sample(state, into: output, mode: .bounded, expected: false))
    }
}
