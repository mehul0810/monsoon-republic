import simd
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class WardrobeClothTests: XCTestCase {
  func testAnchorsStayFixedAndWindMovesHangingCloth() {
    var cloth = WardrobeCloth(kind: .shirt)
    let initial = cloth.positions
    for _ in 0..<240 { cloth.advance(1 / 120, wind: [0, 0, 2]) }
    XCTAssertEqual(Array(cloth.positions.prefix(WardrobeCloth.columns)), Array(initial.prefix(WardrobeCloth.columns)))
    XCTAssertGreaterThan(abs(cloth.positions.last!.z - initial.last!.z), 0.01)
    XCTAssertTrue(cloth.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
  }

  func testSphereBlocksFreeParticlesAndInvalidInputDoesNotAlterState() throws {
    var cloth = WardrobeCloth(kind: .jacket)
    let sphere = try XCTUnwrap(WardrobeCloth.Sphere(center: [0, -0.40, 0], radius: 0.12))
    for _ in 0..<120 { cloth.advance(1 / 120, collider: sphere) }
    for point in cloth.positions.dropFirst(WardrobeCloth.columns) {
      XCTAssertGreaterThanOrEqual(simd_distance(point, sphere.center), sphere.radius - 0.0001)
    }
    let before = cloth.positions
    cloth.advance(.nan)
    cloth.advance(1, wind: [.infinity, 0, 0])
    XCTAssertEqual(before, cloth.positions)
    XCTAssertNil(WardrobeCloth.Sphere(center: .zero, radius: .infinity))
  }

  func testGarmentPanelsHaveBoundedDistinctOutlines() {
    let panels = WardrobeCloth.Kind.allCases.map {
      WardrobeCloth(kind: $0).renderVertices(origin: .zero, color: [1, 1, 1])
    }
    XCTAssertTrue(panels.allSatisfy { !$0.isEmpty && $0.count <= 960 && $0.count.isMultiple(of: 12) })
    XCTAssertGreaterThan(Set(panels.map(\.count)).count, 2)
  }

  func testDisplayStopsOutsideItsBoundedActiveArea() {
    var display = WardrobeDisplay()
    let original = display.vertices().map(\.p)
    for _ in 0..<120 { display.advance(1 / 60, player: [0, 0], velocity: [5, 0]) }
    XCTAssertEqual(original, display.vertices().map(\.p))
    XCTAssertFalse(WardrobeDisplay.isActive(at: [0, 0]))
    XCTAssertTrue(WardrobeDisplay.isActive(at: [46.3, 6.25]))
    for _ in 0..<120 { display.advance(1 / 60, player: [46.3, 6.25], velocity: [2, 0]) }
    XCTAssertNotEqual(original, display.vertices().map(\.p))
  }

  func testHomeShelterAppliesInsideOnly() {
    let layout = KavyaBungalow.layout
    XCTAssertTrue(PhotoCastPreview.sheltered([50, 0], layout: layout))
    XCTAssertFalse(PhotoCastPreview.sheltered([50, -14], layout: layout))
  }

  func testElapsedTimeIsBounded() {
    var short = WardrobeCloth(kind: .briefs), long = short
    short.advance(WardrobeCloth.fixedStep * Float(WardrobeCloth.maxSubsteps))
    long.advance(60)
    XCTAssertEqual(short.positions, long.positions)
  }
}
