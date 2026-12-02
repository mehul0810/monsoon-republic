import Foundation
import MonsoonAssets
import XCTest
@testable import MonsoonApplication

final class BungalowTreeAssetTests: XCTestCase {
  func testBundledTreeIsBoundedAndReusable() throws {
    var total = 0
    for (name,limit) in [("bungalow-tree-leaves",120_000),("bungalow-tree-trunk",90_000)] {
      let url = try DistrictDecoration.quarterResource(name,extension:"bin")
      let (_,count) = try BungalowTreeAsset.read(url,limit:limit)
      total += count
      XCTAssertEqual(try DistrictDecoration.quarterRaster(name,size:1024).count,1024*1024*4)
    }
    XCTAssertEqual(QuarterStreetscape.bungalowTrees.count,16)
    XCTAssertLessThanOrEqual(total * QuarterStreetscape.bungalowTrees.count,3_400_000)
  }

  func testRejectsTruncatedOversizedAndNonfiniteGeometry() {
    var data = Data("MTREE001".utf8)
    data.append(contentsOf:[3,0,0,0])
    data.append(Data(repeating:0,count:3*MemoryLayout<QuarterVertex>.stride))
    XCTAssertEqual(BungalowTreeAsset.validate(data,limit:3),3)
    XCTAssertNil(BungalowTreeAsset.validate(data,limit:2))
    XCTAssertNil(BungalowTreeAsset.validate(data.dropLast(),limit:3))
    data.replaceSubrange(12..<16,with:[0,0,0x80,0x7f])
    XCTAssertNil(BungalowTreeAsset.validate(data,limit:3))
  }
}
