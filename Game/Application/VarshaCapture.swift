import AegisAssets
import AegisCore
import AegisMetal
import AegisPlatform
import Foundation
import Metal
import MonsoonMissions

/// A replay bookmark, never a player profile. Recreate the prefix with the
/// same game inputs and resume capture only after the saved state agrees.
struct VarshaBookmark: Codable, Equatable {
  enum Point: String, Codable { case tea = "chai-ready", exit }
  let version: Int
  let point: Point
  let x, z: UInt32
  let stage: UInt16

  init(_ point: Point, _ scene: SceneSnapshot, _ objective: StreetRouteObjective.Stage) {
    version = 1
    self.point = point
    x = scene.player.position.x.bitPattern
    z = scene.player.position.y.bitPattern
    stage = objective.rawValue
  }

  static func decode(_ data: Data) throws -> Self {
    let value = try JSONDecoder().decode(Self.self, from: data)
    guard value.version == 1, Float(bitPattern: value.x).isFinite, Float(bitPattern: value.z).isFinite,
          value.stage == (value.point == .tea ? StreetRouteObjective.Stage.driveToMarker : .complete).rawValue
    else { throw CheckpointStore.Failure.invalid }
    return value
  }
}

enum VarshaCaptureMode: Equatable {
  case ordinary, save, resume(String)
}

struct VarshaCapture {
  private let writer: CheckpointStore?
  private(set) var pending: VarshaBookmark?

  init(_ mode: VarshaCaptureMode, export: SmokeFrameExport) throws {
    switch mode {
    case .ordinary: writer = nil
    case .save:
      // SmokeFrameExport created this directory exclusively for this run.
      writer = try CheckpointStore(directory: export.directory)
    case .resume(let path):
      writer = nil
      let reader = try CheckpointStore(directory: URL(fileURLWithPath: path))
      guard let data = try reader.load() else { throw CheckpointStore.Failure.invalid }
      pending = try VarshaBookmark.decode(data)
    }
  }

  mutating func shouldRender(_ name: String, scene: SceneSnapshot,
                             stage: StreetRouteObjective.Stage) throws -> Bool {
    guard let point = VarshaBookmark.Point(rawValue: name) else { return pending == nil }
    let current = VarshaBookmark(point, scene, stage)
    if let writer {
      try writer.save(JSONEncoder().encode(current), validate: { _ = try VarshaBookmark.decode($0) })
      print("saved",name,current.x,current.z,current.stage)
    }
    if let saved = pending, point == saved.point {
      guard current == saved else { throw CheckpointStore.Failure.invalid }
      pending = nil
      print("resumed",name,current.x,current.z,current.stage)
    }
    return pending == nil
  }
}

/// Single-executor ownership for synchronous offscreen captures. Every
/// submitted frame is waited by QuarterMotionQA before releasing its owner.
@MainActor
final class VarshaCaptureHost {
  private let session = RuntimeSession<EngineRuntime>()
  var idle: Bool { session.phase == .idle }

  static func extent(_ report: NativeHardwareReport, budget: Int) throws -> (Int, Int) {
    guard let gpu = report.gpu else { throw QuarterDrawError.unavailable }
    for (width,height) in [(1024,576),(640,360)] {
      if OffscreenFramePlan(width: width, height: height, maximumBufferBytes: gpu.maximumBufferBytes,
                            budgetBytes: budget, hdr: true) != nil { return (width,height) }
    }
    throw QuarterDrawError.allocation
  }

  func run(make: () throws -> QuarterPlayRenderer, budget: Int = 16 << 20,
           capture: (QuarterPlayRenderer,Int,Int) throws -> Void) throws {
    let runtime = try session.start {
      guard let config = EngineConfiguration(maximumOwnedResources: 1) else { throw QuarterDrawError.allocation }
      let runtime = EngineRuntime(configuration: config)
      try runtime.start()
      return runtime
    }
    var released = false
    do {
      let handle = try runtime.retainResource(make())
      guard let renderer = handle.resource else { throw QuarterDrawError.unavailable }
      let report = NativeHardwareReport(device: renderer.device, screen: nil)
      let (width,height) = try Self.extent(report, budget: budget)
      try capture(renderer,width,height)
      withExtendedLifetime(handle) {
        session.stop {
          let result = $0.shutdown()
          released = result.completed && result.releasedResourceCount == 1
        }
      }
    } catch {
      session.stop { _ = $0.shutdown() }
      throw error
    }
    guard released else { throw QuarterDrawError.resource }
  }
}
