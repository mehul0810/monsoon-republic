import AegisCore
import AegisPlatform
import Foundation
import Metal
import MonsoonWorld
import simd

/// Predict the next centre cell and build only the new edge of the 5×5
/// window. Physical sectors and their collision still belong to the atlas.
enum RegionalLookahead {
  typealias Sector = RegionalAtlas.Sector
  typealias Point = SIMD2<Float>
  static let limit = 9
  static let bytes = RegionalGroundWindow<Int>.sectorBytes

  static func upcoming(at p: Point, velocity: Point) -> [Sector] {
    guard !RegionalAtlas.rebuilt, p.x.isFinite, p.y.isFinite, RegionalAtlas.bounds.contains(p),
          velocity.x.isFinite, velocity.y.isFinite else { return [] }
    let speed = simd_length(velocity)
    guard speed.isFinite, speed >= 0.65 else { return [] }
    let atlas = RegionalAtlas.bounds
    let edge = RegionalAtlas.sectorSize
    let travel = min(4,0.45*edge/speed)
    let last = atlas.upper-Point(repeating:0.001)
    let q = simd_clamp(p+velocity*travel,atlas.lower,last)
    func cell(_ xy: Point) -> Sector {
      let a = (xy-atlas.lower)/edge
      return Sector(Int(floor(a.x)),Int(floor(a.y)))
    }
    let current = cell(simd_min(p,last)), target = cell(q)
    guard current != target else { return [] }
    let extent = Double(edge)
    // These manifests describe the camera's footprint on the XZ plane.
    // Corner approaches may cross either adjacent cell before the diagonal.
    guard let bounds = WorldSectorLocalBounds(minimum:[0,-1,0],maximum:[extent,1,extent]),
          let from = WorldPosition(meters:[Double(p.x),0,Double(p.y)]),
          let to = WorldPosition(meters:[Double(q.x),0,Double(q.y)]) else { return [] }
    var candidates = [WorldSectorManifest]()
    for z in min(current.z,target.z)...max(current.z,target.z) {
      for x in min(current.x,target.x)...max(current.x,target.x) {
        let sector = Sector(x,z)
        guard sector != current else { continue }
        let corner = sector.lower
        guard let origin = WorldPosition(meters:[Double(corner.x),0,Double(corner.y)]),
              let item = try? WorldSectorManifest(sectorID:(UInt64(z)<<32)|UInt64(x),generationID:1,
                origin:origin,localBounds:bounds,residentBytes:bytes) else { return [] }
        candidates.append(item)
      }
    }
    guard let hits = try? SectorPrediction.ordered(candidates,from:from,to:to,
      maximumCount:3,maximumBytes:3*bytes) else { return [] }
    // One intermediate cell means we cross its edge first. It can require
    // a sector that the final diagonal drops. Reserve that full first edge
    // before spending the remaining slots, then refill on the crossing.
    // Three hits means both side cells are touched only at the corner.
    let direct = hits.count == 3
    let destination = Set(RegionalAtlas.nearby(q))
    var known = Set(RegionalAtlas.nearby(p))
    var wanted = [Sector]()
    for hit in hits {
      let meters = hit.origin.meters
      let center = Point(Float(meters.x),Float(meters.z))+Point(repeating:edge*0.5)
      for sector in RegionalAtlas.nearby(center) where (!direct || destination.contains(sector)) && known.insert(sector).inserted {
        wanted.append(sector)
        if wanted.count == limit { return wanted }
      }
    }
    return wanted
  }
}

/// Single renderer owner. Only immutable procedural input reaches an AEGIS
/// worker. GPU upload, publication and the required-sector fallback stay on
/// the existing render path. A ready result can never postpone a crossing.
final class RegionalGroundAhead {
  typealias Sector = RegionalAtlas.Sector
  typealias Builder = @Sendable (Sector) throws -> QuarterStreetscape
  struct Receipt {
    var admitted = 0, consumed = 0, late = 0, rejected = 0, cancelled = 0
    var peakJobs = 0
    // Fallback counts include cold starts and discontinuous jumps.
    var synchronous = 0, unpredicted = 0, failedWorkers = 0
    var uploadFailures = 0, rolledBack = 0
  }
  private struct ResultKit: Sendable {
    let kit: QuarterStreetscape
    let lease: ResourceResidencyLease
  }

  static let limit = RegionalLookahead.limit
  static let bytes = RegionalLookahead.bytes
  // Reserve double for array growth plus one MiB of loader scratch.
  static let estimate = ResourceResidencyEstimate(logicalByteCount:bytes,estimatedByteCount:2*bytes+(1<<20))!
  private let jobs: EngineJobSystem
  private let budget: ResourceResidencyBudget
  private let monitor: NativeResourcePressureMonitor?
  private let build: Builder
  private var pending = [Sector:EngineJobHandle<ResultKit>]()
  private var lastOrder = [Sector]()
  private var lastTime: Float?
  private var restart: Int?
  private var retryIn = 0
  private(set) var receipt = Receipt()
  var usage: ResourceResidencyBudgetSnapshot { budget.snapshot }
  var outstanding: Int { pending.count }
  var ready: Int { pending.values.filter { if case .success? = $0.outcome { return true }; return false }.count }

  init(device: (any MTLDevice)? = nil, build: @escaping Builder = { QuarterStreetscape(region:$0) }) {
    let maximum = Self.limit*Self.estimate.estimatedByteCount
    let config = EngineJobSystemConfiguration(maximumConcurrentJobs:1,maximumQueuedJobs:Self.limit,
      maximumOutstandingMemoryBytes:maximum)!
    jobs = EngineJobSystem(configuration:config)
    let limits = ResourceResidencyBudgetLimits(maximumDecodePeakEstimatedBytes:0,
      maximumStagingEstimatedBytes:maximum,maximumResidentEstimatedBytes:0,
      maximumInFlightRetirementEstimatedBytes:0,maximumTotalEstimatedBytes:maximum,
      maximumTotalLogicalBytes:Self.bytes*Self.limit,maximumLiveLeaseCount:Self.limit)!
    budget = ResourceResidencyBudget(limits:limits)
    self.build = build
    if let device, let config = Self.policy(limits:limits,physical:ProcessInfo.processInfo.physicalMemory,
                                           workingSet:device.recommendedMaxWorkingSetSize) {
      monitor = NativeResourcePressureMonitor(budget:budget,configuration:config,device:device)
    } else { monitor = nil }
  }

  deinit { jobs.stopAdmission() }

  // Use fresh process and Metal observations. Absence of a Dispatch warning
  // is not a sample of normal system pressure.
  static func policy(limits: ResourceResidencyBudgetLimits, physical: UInt64, workingSet: UInt64)
    -> ResourcePressurePolicy.Configuration? {
    typealias Levels = ResourcePressurePolicy.ByteThresholds
    let maximum = UInt64(limits.maximumTotalEstimatedBytes)
    let host = min(physical,16<<30)/8, gpu = workingSet/8
    guard maximum >= 4, let ledger = Levels(lowWaterBytes:maximum/2,warningBytes:maximum-maximum/18,criticalBytes:maximum),
          let process = Levels(lowWaterBytes:host*3,warningBytes:host*4,criticalBytes:host*6),
          let metal = Levels(lowWaterBytes:gpu*4,warningBytes:gpu*5,criticalBytes:gpu*6) else { return nil }
    return ResourcePressurePolicy.Configuration(budgetLimits:limits,engineEstimateThresholds:ledger,
      maximumOptionalAdmissionEstimatedBytes:maximum,maximumResidencyReductionEstimatedBytes:0,
      minimumRecoverySamples:3,recoveryCooldownNanoseconds:500_000_000,
      processFootprintThresholds:process,metalAllocationThresholds:metal,observesSystemPressure:false)
  }

  static func permits(_ sample: ResourcePressurePolicy.Decision?) -> Int? {
    guard let sample, sample.missingSignals.isEmpty,
          sample.activeSignals.isSubset(of:.engineEstimate) else { return nil }
    switch sample.optionalAdmission {
    case .allow(let bytes): return Int(min(UInt64(limit),bytes/UInt64(estimate.estimatedByteCount)))
    case .deferAdmission: return 0 // Retain completed work at a full ledger.
    }
  }

  /// A pause may last indefinitely. Release completed kits immediately
  /// and leave a running job charged until its own cancellation returns.
  func discard() {
    for handle in pending.values { handle.cancel() }
    receipt.cancelled += pending.count
    pending.removeAll(keepingCapacity:true)
    lastOrder.removeAll(keepingCapacity:true)
    retryIn = 0
    lastTime = nil
    restart = nil
  }

  func beginFrame(time: Float, restart generation: Int) {
    if generation != restart || !time.isFinite || time < (lastTime ?? 0) {
      discard()
      restart = generation
    }
  }

  // After a crossing, the next edge may be only one tick away.
  func crossed() { lastTime = nil }

  func rollback(to before: Receipt) {
    receipt.rolledBack += receipt.consumed-before.consumed
    receipt.consumed = before.consumed
    discard()
  }

  func update(at p: SIMD2<Float>, velocity: SIMD2<Float>, time: Float, restart generation: Int) {
    beginFrame(time:time,restart:generation)
    guard time.isFinite, lastTime.map({ time - $0 >= 0.125 }) ?? true else { return }
    lastTime = time
    let order = RegionalLookahead.upcoming(at:p,velocity:velocity)
    let host = ProcessInfo.processInfo
    guard !order.isEmpty, !host.isLowPowerModeEnabled, host.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue,
          let allowed = Self.permits(monitor?.sample()) else { plan([]); return }
    plan(order,permits:allowed)
  }

  func plan(_ order: [Sector], permits: Int = RegionalLookahead.limit) {
    if order == lastOrder {
      guard retryIn > 0 else { return }
      retryIn -= 1
      guard retryIn == 0 else { return }
    }
    guard order.count <= Self.limit, Set(order).count == order.count,
          order.allSatisfy({ (0..<30).contains($0.x) && (0..<20).contains($0.z) }) else {
      receipt.rejected += 1
      return
    }
    lastOrder = order
    retryIn = 0
    for s in Array(pending.keys) where !order.contains(s) {
      pending.removeValue(forKey:s)?.cancel()
      receipt.cancelled += 1
    }
    var remaining = permits
    for s in order where pending[s] == nil {
      guard remaining > 0 else { retryIn = 4; break }
      do {
        // Capturing the lease keeps canceled work charged until the worker
        // has returned. Completed output keeps the same lease through upload.
        let lease = try budget.admit(Self.estimate,to:.staging)
        let make = build
        pending[s] = try jobs.submit(qos:.utility,estimatedMemoryBytes:Self.estimate.estimatedByteCount) {
          try Task.checkCancellation()
          let kit = try make(s)
          try Task.checkCancellation()
          guard kit.groundFitsSector else { throw QuarterDrawError.allocation }
          return ResultKit(kit:kit,lease:lease)
        }
        remaining -= 1
        receipt.admitted += 1
        receipt.peakJobs = max(receipt.peakJobs,pending.count)
      } catch {
        // An active cancellation can still own a lease. Retry at most
        // twice a second, without polling the worker or waiting for it.
        retryIn = 4
        receipt.rejected += 1
        break
      }
    }
  }

  func upload<T>(_ sector: Sector, using consume: (QuarterStreetscape) throws -> T) throws -> T {
    func uploadKit(_ kit: QuarterStreetscape) throws -> T {
      do { return try consume(kit) }
      catch { receipt.uploadFailures += 1; throw error }
    }
    if let job = pending.removeValue(forKey:sector) {
      switch job.outcome {
      case .success(let payload)?:
        let result = try withExtendedLifetime(payload.lease) { try uploadKit(payload.kit) }
        receipt.consumed += 1
        return result
      case .failure?:
        receipt.failedWorkers += 1
      case nil:
        job.cancel()
        receipt.late += 1
      }
    } else { receipt.unpredicted += 1 }
    receipt.synchronous += 1
    let kit = try build(sector)
    guard kit.groundFitsSector else { throw QuarterDrawError.allocation }
    return try uploadKit(kit)
  }
}

extension QuarterStreetscape {
  var groundFitsSector: Bool {
    let vertices = batches.values.reduce(0) { $0+$1.count }
    return vertices <= RegionalGroundWindow<Int>.sectorBytes/MemoryLayout<QuarterVertex>.stride
  }
}
