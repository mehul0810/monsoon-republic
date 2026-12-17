import AegisCore
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class RegionalGroundWindowTests: XCTestCase {
  func testAllAuthoredGroundBatchesFit() {
    var largest = 0
    for z in 0..<20 {
      for x in 0..<30 {
        let kit = QuarterStreetscape(region: .init(x,z))
        let count = kit.batches.values.reduce(0) { $0 + $1.count }
        largest = max(largest, count * MemoryLayout<QuarterVertex>.stride)
      }
    }
    print("Largest of 600 ground batches", largest)
    XCTAssertGreaterThan(largest, 0)
    XCTAssertLessThanOrEqual(largest, RegionalGroundWindow<Int>.sectorBytes)
  }

  func testGroundRingRollbackReuseAndReturn() throws {
    enum Fault: Error { case upload }
    let west = RegionalAtlas.nearby([-1,0]), east = RegionalAtlas.nearby([1,0])
    var loads = 0
    func load(_ id: RegionalAtlas.Sector) -> RegionalAtlas.Sector { loads += 1; return id }
    let first = try RegionalGroundWindow<RegionalAtlas.Sector>().loading(west, upload: load)
    XCTAssertEqual(first.count, 25)
    XCTAssertEqual(loads, 25)
    XCTAssertThrowsError(try first.loading(east) { id in
      if id == east.last { throw Fault.upload }
      return load(id)
    }) { XCTAssertTrue($0 is Fault) }
    XCTAssertEqual(loads, 29)
    XCTAssertEqual(west.compactMap(first.payload), west)
    XCTAssertThrowsError(try first.loading(west + [east.last!], upload: load))
    XCTAssertThrowsError(try first.loading([west[0],west[0]], upload: load))
    XCTAssertEqual(loads, 29)
    let next = try first.loading(east, upload: load)
    XCTAssertEqual(loads, 34)
    XCTAssertEqual(east.compactMap(next.payload), east)
    XCTAssertNil(next.payload(west[0]))
    let back = try next.loading(west, upload: load)
    XCTAssertEqual(loads, 39)
    XCTAssertEqual(west.compactMap(back.payload), west)
  }

  func testRebasedCornersAcrossReturnAndFailedAdmission() throws {
    typealias Ring = RegionalGroundWindow<Int>
    let west = RegionalAtlas.nearby([-1, 0]), east = RegionalAtlas.nearby([1, 0])
    for distance: Double in [0, 1e12] {
      let base = try XCTUnwrap(WorldPosition(meters: [distance, 0, -distance]))
      var ring = Ring(base: base)
      for (sectors, x) in [(west, -1.25), (east, 1.25), (west, -1.25)] {
        ring = try ring.loading(sectors) { $0.x + 30 * $0.z }
        XCTAssertEqual(ring.count, 25)
        for id in sectors {
          let expected = SIMD3<Float>(Float(id.x * 200 - 3000) - Float(x), 0, Float(id.z * 200 - 3000))
          XCTAssertNil(ring.localCorner(id, near: [.nan, 0], limit: 600))
          XCTAssertNil(ring.localCorner(id, near: [x, 0], limit: 1))
          XCTAssertEqual(ring.localCorner(id, near: [x, 0], limit: 600), expected)
          XCTAssertEqual(ring.payload(id), id.x + 30 * id.z)
        }
      }
    }
    let lossy = Ring(base: try XCTUnwrap(WorldPosition(meters: [1e30, 0, 0])))
    XCTAssertThrowsError(try lossy.loading(west) { _ in XCTFail("unexpected upload"); return 0 })
  }

  func testAuthoredGroundEntityTicksAcrossUnloadAndRebase() throws {
    typealias Sector = RegionalAtlas.Sector
    let west = RegionalAtlas.nearby([-1,0]), east = RegionalAtlas.nearby([1,0])
    let base = try XCTUnwrap(WorldPosition(meters: [1e12, 0, -1e12]))
    var ground = RegionalGroundWindow<QuarterStreetscape>(base: base)
    let store = try EntitySimulation(capacity: 25, maximumCellsPerTick: 25,
      maximumCandidatesPerTick: 25, maximumMutationsPerTick: 25, maximumQueuedDestructions: 1)
    let ids = EntitySimulation.PersistentIdentities<Sector>(in: store)
    let sectors = EntitySimulation.Components<Sector>(in: store)
    let counts = EntitySimulation.Components<Int>(in: store)
    func vertices(_ kit: QuarterStreetscape) -> Int {
      kit.batches.values.reduce(0) { $0 + $1.count }
    }
    func cell(_ s: Sector) -> UInt64 { UInt64(30 * s.z + s.x) }
    var live = [Sector: SimulationEntity]()
    var visits = [Sector: Int]()
    var retired = [Sector: SimulationEntity]()
    for (index, active) in [west, east, west].enumerated() {
      if index == 1 {
        enum Failure: Error { case upload }
        XCTAssertThrowsError(try ground.loading(active) { _ in throw Failure.upload })
        XCTAssertEqual(store.completedTicks, 1)
        XCTAssertTrue(west.allSatisfy { ground.payload($0) != nil })
      }
      ground = try ground.loading(active) { QuarterStreetscape(region: $0) }
      for (sector, handle) in live where ground.payload(sector) == nil {
        try store.destroy(handle)
        retired[sector] = handle
        live[sector] = nil
        XCTAssertNil(ids.entity(for: sector))
        XCTAssertNil(counts[handle])
        XCTAssertNil(sectors[handle])
      }
      for sector in active where live[sector] == nil {
        let p = sector.lower
        let point = try XCTUnwrap(base.offset(by: [Double(p.x), 0, Double(p.y)]))
        let pose = try XCTUnwrap(SceneRenderPose(position: point, orientation: .identity, scale: [1,1,1]))
        let handle = try store.create(.init(pose: pose, cell: cell(sector), activation: .active))
        try ids.bind(sector, to: handle)
        try sectors.set(sector, for: handle)
        try counts.set(vertices(try XCTUnwrap(ground.payload(sector))), for: handle)
        XCTAssertNotEqual(retired[sector], handle)
        live[sector] = handle
      }
      let eye = SIMD2<Double>(index == 1 ? 1.25 : -1.25, 0)
      let origin = try XCTUnwrap(base.offset(by: [eye.x, 0, eye.y]))
      let cells = active.map(cell)
      XCTAssertThrowsError(try store.tick(seconds: 1.0/60, activeCells: cells,
        origin: origin, maximumAxisOffsetMeters: 1) { _ in XCTFail("invalid local frame"); return [] })
      XCTAssertEqual(store.completedTicks, UInt64(index))
      _ = try store.tick(seconds: 1.0/60, activeCells: cells,
        origin: origin, maximumAxisOffsetMeters: 600) { tick in
        XCTAssertEqual(tick.index, UInt64(index))
        let rows = try store.query(sectors, counts, in: store.queryIndex(for: tick))
        XCTAssertEqual(rows.count, 25)
        XCTAssertEqual(Set(rows.map { $0.first }), Set(active))
        for row in rows {
          let sector = row.first
          XCTAssertEqual(ids.entity(for: sector), row.active.entity)
          XCTAssertEqual(ids.id(for: row.active.entity), sector)
          XCTAssertEqual(row.second, vertices(try XCTUnwrap(ground.payload(sector))))
          XCTAssertEqual(row.active.localPosition, ground.localCorner(sector, near: eye, limit: 600))
          visits[sector, default: 0] += 1
        }
        return []
      }
    }
    XCTAssertEqual(store.completedTicks, 3)
    XCTAssertEqual(visits, (west + east + west).reduce(into: [Sector: Int]()) { $0[$1, default: 0] += 1 })
    XCTAssertEqual(retired.count, 10)
  }
}
