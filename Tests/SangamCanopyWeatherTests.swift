import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SangamCanopyWeatherTests: XCTestCase {
  func testCanopySheltersOnlyItsActualRegionAndClothesDry() throws {
    let layout = try DistrictLayout.loadRegion()
    let shop = RegionalShops.sangam
    let canopy = SangamStorefront.canopyBounds(shop)
    let mid = (canopy.lower + canopy.upper) / 2
    let outside = SIMD2<Float>(canopy.lower.x-0.25,mid.y)
    XCTAssertTrue(PhotoCastPreview.sheltered(mid,layout:layout))
    XCTAssertFalse(PhotoCastPreview.sheltered(outside,layout:layout))
    XCTAssertFalse(PhotoCastPreview.sheltered(mid,layout:try DistrictLayout.loadQuarter()))

    var climate = CastClimate()
    var rain = QuarterWeather()
    rain.advance(44)
    for _ in 0..<720 {
      climate.advance(weather:rain,covered:PhotoCastPreview.sheltered(outside,layout:layout),dt:1/60)
    }
    let wet = climate.moisture
    XCTAssertGreaterThan(wet,0.75)
    for _ in 0..<720 {
      climate.advance(weather:rain,covered:PhotoCastPreview.sheltered(mid,layout:layout),dt:1/60)
    }
    XCTAssertLessThan(climate.moisture,wet*0.5)
  }

  func testCameraClipsAgainstCanopyAboveActor() {
    let shop = RegionalShops.sangam
    let bounds = SangamStorefront.canopyBounds(shop)
    let center = (bounds.lower+bounds.upper)/2
    let target = SIMD3<Float>(center.x,shop.floorY+1.3,center.y)
    let requested = SIMD3<Float>(center.x-0.4,shop.floorY+3.1,center.y)
    let eye = FollowCamera.clearEye(anchor:center,target:target,eye:requested,
                                    blockers:[],occluders:SangamStorefront.cameraOccluders)
    XCTAssertLessThan(eye.y,shop.floorY+SangamStorefront.outerCanopyHeight)
    XCTAssertGreaterThan(eye.y,target.y)
    let low = SIMD3<Float>(center.x-0.4,shop.floorY+1.8,center.y)
    XCTAssertEqual(FollowCamera.clearEye(anchor:center,target:target,eye:low,
                                        blockers:[],occluders:SangamStorefront.cameraOccluders),low)
  }

  func testFabricMeetsWallAcrossTheEntry() {
    let shop = RegionalShops.sangam
    let bounds = SangamStorefront.canopyBounds(shop)
    XCTAssertEqual(bounds.upper.x,shop.interior.bounds.lower.x,accuracy:0.0001)
    XCTAssertTrue(bounds.contains(shop.outside))
    XCTAssertGreaterThan(SangamStorefront.outerCanopyHeight,2.2)
  }
}
