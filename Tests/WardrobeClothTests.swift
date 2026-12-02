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
    for vertex in cloth.renderVertices(origin: .zero, color: [1, 1, 1]) {
      XCTAssertGreaterThanOrEqual(simd_distance(SIMD3(vertex.p.x, vertex.p.y, vertex.p.z), sphere.center),
                                  sphere.radius - 0.0002)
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
    XCTAssertTrue(WardrobeDisplay.isActive(at: KavyaBungalow.wardrobeApproach))
    for _ in 0..<120 { display.advance(1 / 60, player: KavyaBungalow.wardrobeApproach, velocity: [2, 0]) }
    XCTAssertNotEqual(original, display.vertices().map(\.p))
  }

  func testWardrobeProxyCanReachGarmentsFromAValidPlayerPosition() {
    let validApproach = SIMD2<Float>(44.5, 4.10)
    XCTAssertFalse(KavyaBungalow.wardrobe.contains(validApproach, margin: 0.28))
    var contact = WardrobeDisplay(), control = WardrobeDisplay()
    for _ in 0..<120 {
      contact.advance(1 / 120, player: validApproach, velocity: .zero, facing: 0)
      control.advance(1 / 120, player: [44.5, 5.1], velocity: .zero, facing: 0)
    }
    let a = contact.vertices().map(\.p), b = control.vertices().map(\.p)
    XCTAssertEqual(a.count, b.count)
    let maxDisplacement = zip(a, b).map { simd_distance($0, $1) }.max() ?? 0
    XCTAssertGreaterThan(maxDisplacement, 0.01)
  }

  func testContactFollowsPlayerFacingAndPosture() {
    var toward = WardrobeDisplay(), away = WardrobeDisplay(), jumped = WardrobeDisplay()
    for _ in 0..<120 {
      toward.advance(1 / 120, player: [44.5, 4.10], velocity: .zero, facing: 0)
      away.advance(1 / 120, player: [44.5, 4.10], velocity: .zero, facing: .pi)
      jumped.advance(1 / 120, player: [44.5, 4.10], velocity: .zero, facing: 0, chestHeight: 2.6)
    }
    let a = toward.vertices().map(\.p)
    XCTAssertNotEqual(a, away.vertices().map(\.p))
    XCTAssertNotEqual(a, jumped.vertices().map(\.p))
  }

  func testVelocityReversalReversesTheAirflowResponse() {
    var left = WardrobeDisplay(), right = WardrobeDisplay()
    for _ in 0..<120 {
      left.advance(1 / 120, player: [44.5, 5.1], velocity: [0, -2])
      right.advance(1 / 120, player: [44.5, 5.1], velocity: [0, 2])
    }
    let a = left.vertices().map(\.p), b = right.vertices().map(\.p)
    XCTAssertEqual(a.count, b.count)
    let averageDifference = zip(a,b).reduce(Float(0)) { $0 + ($1.0.z - $1.1.z) } / Float(a.count)
    XCTAssertGreaterThan(averageDifference, 0.01)
  }

  func testGarmentsHaveFiniteVolumetricDepthAndRemainBounded() {
    for kind in WardrobeCloth.Kind.allCases {
      let vertices = WardrobeCloth(kind: kind).renderVertices(origin: .zero, color: [1,1,1])
      XCTAssertLessThanOrEqual(vertices.count, 960)
      XCTAssertTrue(vertices.allSatisfy { $0.p.x.isFinite && $0.p.y.isFinite && $0.p.z.isFinite })
      let depths = vertices.map(\.p.z)
      XCTAssertGreaterThan((depths.max() ?? 0) - (depths.min() ?? 0), 0.01)
    }
  }

  func testRenderKeyTracksActiveChangesAndIndependentCopies() {
    var display = WardrobeDisplay()
    let initial = display.renderKey
    display.advance(1 / 60, player: [0,0], velocity: .zero)
    XCTAssertEqual(display.renderKey, initial)
    var fork = display
    display.advance(1 / 60, player: KavyaBungalow.wardrobeApproach, velocity: [1,0])
    fork.advance(1 / 60, player: KavyaBungalow.wardrobeApproach, velocity: [-1,0])
    XCTAssertNotEqual(display.renderKey, initial)
    XCTAssertNotEqual(display.renderKey, fork.renderKey)
  }

  func testHomeShelterAppliesInsideOnly() {
    let layout = KavyaBungalow.layout
    XCTAssertTrue(PhotoCastPreview.sheltered([50, 0], layout: layout))
    XCTAssertTrue(PhotoCastPreview.sheltered([50, -9], layout: layout))
    XCTAssertFalse(PhotoCastPreview.sheltered([50, -14], layout: layout))
  }

  func testElapsedTimeIsBounded() {
    var short = WardrobeCloth(kind: .briefs), long = short
    short.advance(WardrobeCloth.fixedStep * Float(WardrobeCloth.maxSubsteps))
    long.advance(60)
    XCTAssertEqual(short.positions, long.positions)
  }
}
