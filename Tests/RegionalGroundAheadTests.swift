import AegisCore
import MonsoonWorld
import os
import XCTest
@testable import MonsoonApplication

final class RegionalGroundAheadTests: XCTestCase {
  typealias Sector = RegionalAtlas.Sector
  typealias Ahead = RegionalGroundAhead

  func testForecastOrdersOnlyTheNewEdgeInBothDirectionsAndAtCorners() throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard coast only") }
    let cases: [(SIMD2<Float>,SIMD2<Float>,Int)] = [
      ([774,48],[12,0],5), ([821,48],[-12,0],5),
      ([779,179],[8,8],9), ([821,221],[-7,-7],9),
      ([600.2,26],[-1,0],5), ([-3000,-3000],[-15,-15],0),
      ([2999.5,999.9],[10,6],0), ([3000,1000],[0,3],0),
      ([722,48],[10,0],0), ([774,48],[0,0],0)
    ]
    for (p,v,count) in cases {
      let ordered = RegionalLookahead.upcoming(at:p,velocity:v)
      let reference = Set(RegionalAtlas.nearby(p+v*4)).subtracting(RegionalAtlas.nearby(p))
      XCTAssertEqual(ordered.count,count,"\(p)")
      XCTAssertEqual(Set(ordered),reference,"\(p)")
      XCTAssertEqual(ordered,RegionalLookahead.upcoming(at:p,velocity:v))
    }
    for invalid: Float in [.infinity,-.infinity,.nan,.greatestFiniteMagnitude] {
      XCTAssertTrue(RegionalLookahead.upcoming(at:[invalid,40],velocity:[10,0]).isEmpty)
      XCTAssertTrue(RegionalLookahead.upcoming(at:[780,40],velocity:[invalid,0]).isEmpty)
    }
  }

  @MainActor func testObliqueApproachesFillTheFirstEdgeAndRefillOnEntry() async throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard coast only") }
    typealias Point = SIMD2<Float>
    let cases: [(Point,Point,Point)] = [
      ([790,180],[10,10],[801,191]), ([780,190],[10,10],[791,201]),
      ([810,220],[-10,-10],[799,209]), ([820,210],[-10,-10],[809,199]),
      ([790,220],[10,-10],[801,209]), ([810,180],[-10,10],[799,191]),
      ([779,182],[8,8],[798,201])
    ]
    for (start,v,mid) in cases {
      let ahead = Ahead { _ in QuarterStreetscape() }
      var window = try RegionalGroundWindow<Sector>().loading(RegionalAtlas.nearby(start)) { $0 }
      var point = start
      for target in [mid,start+v*4] {
        let wanted = RegionalAtlas.nearby(target)
        let previous = Set(RegionalAtlas.nearby(point))
        let additions = Set(wanted).subtracting(previous)
        let forecast = RegionalLookahead.upcoming(at:point,velocity:v)
        XCTAssertEqual(Set(forecast.prefix(additions.count)),additions,"\(point) → \(target)")
        XCTAssertLessThanOrEqual(forecast.count,Ahead.limit)
        ahead.plan(forecast)
        for _ in 0..<1000 where ahead.ready != forecast.count { try await Task.sleep(for:.milliseconds(1)) }
        XCTAssertEqual(ahead.ready,forecast.count)
        window = try window.loading(wanted) { sector in
          try ahead.upload(sector) { _ in sector }
        }
        ahead.crossed()
        XCTAssertEqual(window.count,25)
        for id in wanted { XCTAssertEqual(window.payload(id),id) }
        point = target
      }
      XCTAssertEqual(ahead.receipt.consumed,10)
      XCTAssertEqual(ahead.receipt.synchronous,0)
      XCTAssertEqual(ahead.outstanding,0)
      XCTAssertEqual(ahead.receipt.peakJobs,9)
    }
  }

  @MainActor func testTwoCornersWithinTheCooldownUseOneFallbackThenResume() async throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard coast only") }
    let maximum = Ahead.estimate.estimatedByteCount*9
    let limits = try XCTUnwrap(ResourceResidencyBudgetLimits(maximumDecodePeakEstimatedBytes:0,
      maximumStagingEstimatedBytes:maximum,maximumResidentEstimatedBytes:0,
      maximumInFlightRetirementEstimatedBytes:0,maximumTotalEstimatedBytes:maximum,
      maximumTotalLogicalBytes:Ahead.bytes*9,maximumLiveLeaseCount:9))
    var policy = ResourcePressurePolicy(configuration:try XCTUnwrap(
      Ahead.policy(limits:limits,physical:16<<30,workingSet:8<<30)))
    let ledger = ResourceResidencyBudget(limits:limits)
    let ahead = Ahead { _ in QuarterStreetscape() }
    // Feed the real policy a matching count of reservations and stable
    // physical readings without relying on pressure on the test host.
    func permits(at ms: UInt64) throws -> Int {
      let leases = try (0..<ahead.outstanding).map { _ in try ledger.admit(Ahead.estimate,to:.staging) }
      defer { for lease in leases { XCTAssertTrue(ledger.release(lease)) } }
      ledger.record(.init(source:.processPhysicalFootprint,byteCount:1<<30))
      ledger.record(.init(source:.metalDeviceAllocation,byteCount:2<<30))
      return try XCTUnwrap(Ahead.permits(policy.evaluate(.init(residency:ledger.snapshot,
        systemPressure:nil,monotonicTimeNanoseconds:ms*1_000_000))))
    }
    let first = SIMD2<Float>(779,182), v = SIMD2<Float>(8,8)
    let mid = SIMD2<Float>(798,201), last = SIMD2<Float>(801,204)
    let forecast = RegionalLookahead.upcoming(at:first,velocity:v)
    XCTAssertEqual(forecast.count,9)
    ahead.plan(forecast,permits:try permits(at:0))
    for _ in 0..<1000 where ahead.ready != 9 { try await Task.sleep(for:.milliseconds(1)) }
    XCTAssertEqual(ahead.ready,9)
    XCTAssertEqual(try permits(at:125),0)
    var window = try RegionalGroundWindow<Sector>().loading(RegionalAtlas.nearby(first)) { $0 }
    for p in [mid,last] {
      let wanted = RegionalAtlas.nearby(p)
      window = try window.loading(wanted) { s in try ahead.upload(s) { _ in s } }
      ahead.crossed()
      for id in wanted { XCTAssertEqual(window.payload(id),id) }
      if p == mid {
        XCTAssertEqual(ahead.outstanding,4)
        for t: UInt64 in [250,375,500] {
          let allowed = try permits(at:t)
          XCTAssertEqual(allowed,0)
          ahead.plan(RegionalLookahead.upcoming(at:mid,velocity:v),permits:allowed)
        }
      }
    }
    XCTAssertEqual(ahead.receipt.consumed,9)
    XCTAssertEqual(ahead.receipt.unpredicted,1)
    XCTAssertEqual(ahead.receipt.synchronous,1)
    XCTAssertEqual(ahead.outstanding,0)
    XCTAssertEqual(window.count,25)
    let reverse = RegionalLookahead.upcoming(at:last,velocity:-v)
    XCTAssertFalse(reverse.isEmpty)
    for t: UInt64 in [625,750,875,1000,1125,1250] { ahead.plan(reverse,permits:try permits(at:t)) }
    XCTAssertEqual(ahead.outstanding,reverse.count)
    XCTAssertLessThanOrEqual(ahead.usage.peakLiveLeaseCount,9)
    ahead.discard()
  }

  @MainActor func testPauseDiscardsReadyQueuedAndRunningJobsWithoutAnotherFrame() async throws {
    let gate = DispatchSemaphore(value:0)
    defer { gate.signal() }
    let active = OSAllocatedUnfairLock(initialState:false)
    let first = Sector(21,13), second = Sector(21,14), third = Sector(21,15)
    let ahead = Ahead { s in
      if s == second {
        active.withLock { $0 = true }
        _ = gate.wait(timeout:.now()+5)
      }
      return QuarterStreetscape()
    }
    ahead.beginFrame(time:17,restart:0)
    ahead.plan([first,second,third])
    for _ in 0..<1000 {
      if active.withLock({ $0 }) { break }
      try await Task.sleep(for:.milliseconds(1))
    }
    XCTAssertTrue(active.withLock { $0 })
    XCTAssertEqual(ahead.ready,1)
    ahead.discard()
    ahead.discard()
    XCTAssertEqual(ahead.outstanding,0)
    XCTAssertEqual(ahead.receipt.cancelled,3)
    XCTAssertGreaterThanOrEqual(ahead.usage.liveLeaseCount,1)
    gate.signal()
    for _ in 0..<1000 where ahead.usage.liveLeaseCount != 0 { try await Task.sleep(for:.milliseconds(1)) }
    XCTAssertEqual(ahead.usage.currentEstimatedByteCount,0)
    ahead.beginFrame(time:17,restart:0)
    ahead.plan([first])
    XCTAssertEqual(ahead.outstanding,1)
    ahead.beginFrame(time:0,restart:1)
    XCTAssertEqual(ahead.outstanding,0)
  }

  @MainActor func testFailedWorkerFallbackAndUnpublishedStageAreCountedSeparately() async throws {
    enum Fault: Error { case failed }
    let worker = Sector(21,14), ready = Sector(21,15)
    let ahead = Ahead { id in
      if id == worker && !Thread.isMainThread { throw Fault.failed }
      return QuarterStreetscape()
    }
    ahead.plan([worker,ready])
    for _ in 0..<1000 where ahead.ready != 1 { try await Task.sleep(for:.milliseconds(1)) }
    XCTAssertEqual(ahead.ready,1)
    let before = ahead.receipt
    _ = try ahead.upload(worker) { _ in 1 }
    _ = try ahead.upload(ready) { _ in 1 }
    XCTAssertEqual(ahead.receipt.failedWorkers,1)
    XCTAssertEqual(ahead.receipt.synchronous,1)
    XCTAssertEqual(ahead.receipt.unpredicted,0)
    XCTAssertEqual(ahead.receipt.consumed,1)
    ahead.rollback(to:before)
    XCTAssertEqual(ahead.receipt.rolledBack,1)
    XCTAssertEqual(ahead.receipt.consumed,0)
    XCTAssertEqual(ahead.receipt.synchronous,1)
  }

  @MainActor func testReadySectorsAreByteIdenticalAndAThrowingUploadDoesNotPublish() async throws {
    guard !RegionalAtlas.rebuilt else { throw XCTSkip("Standard coast only") }
    let order = RegionalLookahead.upcoming(at:[774,48],velocity:[12,0])
    let ahead = Ahead()
    ahead.plan(order)
    ahead.plan(order)
    for _ in 0..<3000 where ahead.ready != 5 { try await Task.sleep(for:.milliseconds(1)) }
    XCTAssertEqual(ahead.ready,5)
    XCTAssertEqual(ahead.receipt.admitted,5)
    XCTAssertEqual(ahead.usage.peakLiveLeaseCount,5)
    let first = try RegionalGroundWindow<Int>().loading(RegionalAtlas.nearby([774,48])) { $0.x }
    let next = RegionalAtlas.nearby([802,48])
    enum Failed: Error { case upload }
    XCTAssertThrowsError(try first.loading(next) { id in
      try ahead.upload(id) { _ -> Int in throw Failed.upload }
    }) { XCTAssertTrue($0 is Failed) }
    XCTAssertNil(first.payload(try XCTUnwrap(order.first)))
    XCTAssertEqual(first.count,25)
    let committed = try first.loading(next) { id in
      try ahead.upload(id) { kit in
        let expected = QuarterStreetscape(region:id)
        XCTAssertTrue(kit.groundFitsSector)
        XCTAssertEqual(kit.regionalPaintedPrefix,expected.regionalPaintedPrefix)
        XCTAssertEqual(Set(kit.batches.keys),Set(expected.batches.keys))
        for (kind,batch) in expected.batches {
          let actual = try XCTUnwrap(kit.batches[kind])
          XCTAssertTrue(batch.withUnsafeBytes { bytes in actual.withUnsafeBytes { bytes.elementsEqual($0) } })
        }
        return id.x
      }
    }
    XCTAssertEqual(committed.count,25)
    XCTAssertEqual(ahead.receipt.consumed,4)
    XCTAssertEqual(ahead.receipt.unpredicted,1)
    XCTAssertEqual(ahead.receipt.synchronous,1)
    XCTAssertEqual(ahead.receipt.uploadFailures,1)
    XCTAssertEqual(ahead.outstanding,0)
    for _ in 0..<500 where ahead.usage.liveLeaseCount != 0 { try await Task.sleep(for:.milliseconds(1)) }
    XCTAssertEqual(ahead.usage.currentEstimatedByteCount,0)
  }

  @MainActor func testLateBuilderDoesNotBlockCrossingAndKeepsItsChargeUntilRetirement() async throws {
    let hold = DispatchSemaphore(value:0)
    let entered = OSAllocatedUnfairLock(initialState:false)
    let ahead = Ahead { sector in
      if !Thread.isMainThread {
        entered.withLock { $0 = true }
        _ = hold.wait(timeout:.now()+5)
      }
      return QuarterStreetscape(region:sector)
    }
    defer { hold.signal() }
    let id = Sector(21,15)
    ahead.plan([id])
    for _ in 0..<1000 {
      if entered.withLock({ $0 }) { break }
      try await Task.sleep(for:.milliseconds(1))
    }
    XCTAssertTrue(entered.withLock { $0 })
    let kit = try ahead.upload(id) { $0 }
    XCTAssertFalse(kit.batches.isEmpty)
    XCTAssertEqual(ahead.receipt.late,1)
    XCTAssertEqual(ahead.receipt.synchronous,1)
    XCTAssertEqual(ahead.receipt.unpredicted,0)
    XCTAssertEqual(ahead.usage.liveLeaseCount,1)
    hold.signal()
    for _ in 0..<1000 where ahead.usage.liveLeaseCount != 0 { try await Task.sleep(for:.milliseconds(1)) }
    XCTAssertEqual(ahead.usage.liveLeaseCount,0)
    XCTAssertEqual(ahead.outstanding,0)
  }

  @MainActor func testBudgetRetryAndRestartBoundReversedRequests() async throws {
    let ahead = Ahead { _ in QuarterStreetscape() }
    let diagonal = (0..<9).map { Sector(14+$0,13) }
    ahead.plan(diagonal+[Sector(23,13)])
    ahead.plan([diagonal[0],diagonal[0]])
    ahead.plan([Sector(-1,0)])
    XCTAssertEqual(ahead.receipt.rejected,3)
    XCTAssertEqual(ahead.outstanding,0)
    ahead.plan(diagonal,permits:2)
    XCTAssertEqual(ahead.outstanding,2)
    for _ in 0..<4 { ahead.plan(diagonal) }
    XCTAssertEqual(ahead.outstanding,9)
    XCTAssertEqual(ahead.usage.peakLiveLeaseCount,9)
    XCTAssertEqual(ahead.usage.peakEstimatedByteCount,9*Ahead.estimate.estimatedByteCount)
    ahead.update(at:.zero,velocity:.zero,time:0,restart:1)
    XCTAssertEqual(ahead.receipt.cancelled,9)
    XCTAssertEqual(ahead.outstanding,0)
    for _ in 0..<1000 where ahead.usage.liveLeaseCount != 0 { try await Task.sleep(for:.milliseconds(1)) }
    XCTAssertEqual(ahead.usage.liveLeaseCount,0)
  }

  func testPressureNeedsFreshPhysicalAndDeviceSignalsAndRecoversGradually() throws {
    let maximum = Ahead.estimate.estimatedByteCount*9
    let limits = try XCTUnwrap(ResourceResidencyBudgetLimits(maximumDecodePeakEstimatedBytes:0,
      maximumStagingEstimatedBytes:maximum,maximumResidentEstimatedBytes:0,
      maximumInFlightRetirementEstimatedBytes:0,maximumTotalEstimatedBytes:maximum,
      maximumTotalLogicalBytes:Ahead.bytes*9,maximumLiveLeaseCount:9))
    let config = try XCTUnwrap(Ahead.policy(limits:limits,physical:16<<30,workingSet:8<<30))
    XCTAssertNil(Ahead.policy(limits:limits,physical:16<<30,workingSet:0))
    XCTAssertNil(Ahead.permits(nil))
    let ledger = ResourceResidencyBudget(limits:limits)
    var policy = ResourcePressurePolicy(configuration:config)
    func read(_ time: UInt64) -> Int? {
      Ahead.permits(policy.evaluate(.init(residency:ledger.snapshot,systemPressure:nil,
                                          monotonicTimeNanoseconds:time)))
    }
    XCTAssertNil(read(0))
    ledger.record(.init(source:.processPhysicalFootprint,byteCount:1<<30))
    XCTAssertNil(read(1))
    ledger.record(.init(source:.metalDeviceAllocation,byteCount:2<<30))
    // Telemetry loss itself escalates the policy. Three consecutive
    // healthy samples and the full cooldown are required to reopen it.
    XCTAssertEqual(read(2),0)
    XCTAssertEqual(read(3),0)
    XCTAssertEqual(read(600_000_000),9)
    let lease = try ledger.admit(Ahead.estimate,to:.staging)
    XCTAssertEqual(read(600_000_001),8)
    XCTAssertTrue(ledger.release(lease))
    ledger.record(.init(source:.metalDeviceAllocation,byteCount:6<<30))
    XCTAssertNil(read(600_000_002))
    ledger.record(.init(source:.metalDeviceAllocation,byteCount:2<<30))
    XCTAssertEqual(read(600_000_003),0)
    XCTAssertEqual(read(600_000_004),0)
    XCTAssertEqual(read(1_200_000_000),9)
    ledger.record(.init(source:.processPhysicalFootprint,byteCount:9<<30))
    XCTAssertNil(read(1_300_000_000))
  }
}
