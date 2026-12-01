import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class QuarterContactOcclusionTests: XCTestCase {
    func testContactOcclusionShadesTheAuthoredCounterWithoutBrighteningIt() throws {
        try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "Requires a Metal GPU")
        let layout = try DistrictLayout.loadQuarter()
        var counterStudy: QuarterSession?
        try QuarterMotionQA.replay(layout: layout) { state, name in
            if name == "counter-study" { counterStudy = state }
        }
        let state = try XCTUnwrap(counterStudy)
        let renderer = try QuarterPlayRenderer(
            layout: layout, art: DistrictDecoration.quarterArt(), appearance: QuarterAppearance(),
            occluders: DistrictDecoration.roomAwningCameraOccluders(for: DistrictDecoration.roomAwning())
        )
        let width = 640, height = 360
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false
        )
        descriptor.storageMode = .shared
        descriptor.usage = .renderTarget
        let output = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        func capture(contact: Bool) throws -> [UInt32] {
            let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
            try renderer.encode(state, into: output, command: command, contactEnabled: contact)
            command.commit()
            command.waitUntilCompleted()
            XCTAssertEqual(command.status, .completed)
            var pixels = [UInt32](repeating: 0, count: width * height)
            pixels.withUnsafeMutableBytes {
                output.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                                from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            return pixels
        }
        let control = try capture(contact: false)
        let shaded = try capture(contact: true)
        var darkened = 0
        var brightened = 0
        for (a, b) in zip(control, shaded) {
            var darkest = 0
            var brightest = 0
            for lane in [0, 8, 16] {
                let difference = Int((a >> lane) & 255) - Int((b >> lane) & 255)
                darkest = max(darkest, difference)
                brightest = max(brightest, -difference)
            }
            if darkest > 1 { darkened += 1 }
            if brightest > 1 { brightened += 1 }
        }
        XCTAssertGreaterThan(darkened, width * height / 100)
        XCTAssertLessThanOrEqual(brightened, width * height / 10_000)
    }
}
