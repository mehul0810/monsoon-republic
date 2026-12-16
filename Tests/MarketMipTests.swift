import Metal
@testable import MonsoonApplication
import XCTest

final class MarketMipTests: XCTestCase {
  func testSetupBudgetIncludesTheFourCompleteChains() throws {
    XCTAssertNil(MarketMipPlan(mode: "baseline", recommendedBytes: .max))
    let compact = try XCTUnwrap(MarketMipPlan(mode: "compact", recommendedBytes: .max))
    let full = try XCTUnwrap(MarketMipPlan(mode: "full", recommendedBytes: 0))
    XCTAssertEqual(compact.residency.logicalByteCount, 118_838_611)
    XCTAssertEqual(full.residency.logicalByteCount, 475_354_451)
    let threshold = UInt64(full.residency.logicalByteCount) * 64
    XCTAssertEqual(MarketMipPlan(mode: nil, recommendedBytes: threshold-1)?.residency.firstLevel, 1)
    XCTAssertEqual(MarketMipPlan(mode: nil, recommendedBytes: threshold)?.residency.firstLevel, 0)
  }

  func testCompactBakeMatchesTheFullScaleMortarPattern() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
      throw XCTSkip("Requires Metal")
    }
    let library = try QuarterShader.makeLibrary(device)
    let plan = try XCTUnwrap(MarketMipPlan(mode: "compact", recommendedBytes: 0))
    func patch(_ tier: MarketMipPlan?, level: Int) throws -> [UInt8] {
      let maps = try CityMaterials.bake(device: device, queue: queue, library: library,
                                        requiredFinishes: [.castConcrete], market: tier)
      let map = try XCTUnwrap(maps[.castConcrete])
      XCTAssertEqual(map.width >> level, 4096)
      let buffer = try XCTUnwrap(device.makeBuffer(length: 256*256, options: .storageModeShared))
      let command = try XCTUnwrap(queue.makeCommandBuffer())
      let blit = try XCTUnwrap(command.makeBlitCommandEncoder())
      blit.copy(from: map, sourceSlice: 0, sourceLevel: level, sourceOrigin: .init(x: 0, y: 0, z: 0),
                sourceSize: .init(width: 256, height: 256, depth: 1), to: buffer, destinationOffset: 0,
                destinationBytesPerRow: 256, destinationBytesPerImage: 256*256)
      blit.endEncoding()
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed)
      return Array(UnsafeBufferPointer(start: buffer.contents().assumingMemoryBound(to: UInt8.self),
                                       count: buffer.length))
    }
    let reference = try patch(nil, level: 1)
    let compact = try patch(plan, level: 0)
    XCTAssertGreaterThan(Set(reference).count, 10)
    // R8 before versus after filtering can round one byte differently.
    XCTAssertLessThanOrEqual(zip(reference, compact).map { abs(Int($0) - Int($1)) }.max() ?? 255, 1)
  }
}
