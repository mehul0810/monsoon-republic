import AegisCore
import AegisMetal
import AppKit
import Metal
@testable import MonsoonApplication
import MonsoonWorld
import QuartzCore
import XCTest
import simd

final class PresentedGraphTests: XCTestCase {
  @MainActor
  func testMarketSessionBounds() throws {
    XCTAssertEqual(try MarketPresentation.presentationDepth(nil, benchmark: true), 1)
    XCTAssertEqual(try MarketPresentation.presentationDepth("1", benchmark: false), 1)
    XCTAssertEqual(try MarketPresentation.presentationDepth("2", benchmark: true), 2)
    XCTAssertThrowsError(try MarketPresentation.presentationDepth("2", benchmark: false))
    for value in ["", "-1", "0", "3", "02"] {
      XCTAssertThrowsError(try MarketPresentation.presentationDepth(value, benchmark: true))
    }
    XCTAssertNil(try MarketPresentation.benchmarkDuration(nil))
    for duration in ["15", "1800", "7200"] {
      XCTAssertEqual(try MarketPresentation.benchmarkDuration(duration), Double(duration))
    }
    for invalid in ["", "0", "16", "-1", "7201", "nan"] {
      XCTAssertThrowsError(try MarketPresentation.benchmarkDuration(invalid))
    }
    let resident = try MarketPresentation.residentBytes()
    XCTAssertGreaterThan(resident, 0)
    func encode(_ times: [Double]) throws -> Data {
      try MarketPresentation.Lap(lap: 2, timestamps: times, residentBytes: resident,
                                 gpuBytes: 1234).line(after: 1)
    }
    let timestamps = (2...23).map { Double($0) }
    let bytes = try encode(timestamps)
    XCTAssertEqual(bytes.last, 10)
    let record = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    XCTAssertEqual(Set(record.keys), ["lap", "residentBytes", "gpuBytes", "timestamps"])
    XCTAssertEqual(record["timestamps"] as? [Double], timestamps)
    XCTAssertThrowsError(try encode(Array(timestamps.dropLast())))
    for value in [0.0, 1.0, 3.0, 4.0, Double.nan, Double.infinity] {
      XCTAssertThrowsError(try encode([value] + timestamps.dropFirst()))
    }
  }

  private final class Panel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
  }

  @MainActor
  func testVehicleGraphAcrossResize() throws {
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let catalog = try ParkedVehicle.ambulance.load()
    let vehicle = try ParkedVehicle.ambulance.meshes(catalog)
    func id(_ value: UInt64) -> SceneRenderIdentifier { SceneRenderIdentifier(rawValue: value)! }
    let meshes = [
      SceneRenderMesh(identifier: id(1), mesh: vehicle.body),
      SceneRenderMesh(identifier: id(2), mesh: vehicle.wheel)
    ]
    let plan = SceneSnapshotRendererBudget.standard.chargingUploadStaging()
    func accounting(staging: Int, leases: Int) throws -> ResourceResidencyBudget {
      let limits = try XCTUnwrap(ResourceResidencyBudgetLimits(
        maximumDecodePeakEstimatedBytes:0, maximumStagingEstimatedBytes:staging,
        maximumResidentEstimatedBytes:64 << 20, maximumInFlightRetirementEstimatedBytes:0,
        maximumTotalEstimatedBytes:80 << 20, maximumTotalLogicalBytes:64 << 20,
        maximumLiveLeaseCount:leases))
      return ResourceResidencyBudget(limits:limits)
    }
    func load(_ shared: ResourceResidencyBudget) throws -> SceneSnapshotRenderer {
      try SceneSnapshotRenderer(device:device,color:.bgra8Unorm_srgb,meshes:meshes,
                                budget:plan,sharedBudget:shared)
    }
    let denied = try accounting(staging:0,leases:2)
    let before = denied.snapshot
    XCTAssertThrowsError(try load(denied)) { error in
      guard case ResourceResidencyBudgetError.phaseBudgetExceeded(.staging,let required,0) = error
      else { return XCTFail("Unexpected upload denial: \(error)") }
      XCTAssertGreaterThan(required,0)
    }
    XCTAssertEqual(denied.snapshot,before)
    let shared = try accounting(staging:16 << 20,leases:2)
    let renderer = try load(shared)
    let ready = shared.snapshot
    XCTAssertGreaterThan(ready.staging.peakEstimatedByteCount,0)
    XCTAssertEqual(ready.staging.estimatedByteCount,0)
    XCTAssertEqual(ready.liveLeaseCount,1)
    XCTAssertGreaterThan(ready.resident.estimatedByteCount,0)
    let instances = try ([SIMD3<Float>.zero] + catalog.wheels).enumerated().map { i, point in
      let pose = try XCTUnwrap(SceneRenderPose(position: WorldPosition(meters: SIMD3<Double>(point))!,
        orientation: point.x < 0 ? SceneRenderOrientation(xyzw: [0,1,0,0])! : .identity, scale: [1,1,1]))
      return SceneRenderInstance(identifier: id(10 + UInt64(i)), entityIdentifier: id(20 + UInt64(i)),
        meshIdentifier: id(i == 0 ? 1 : 2), previousPose: pose, currentPose: pose, visibilityMask: .max)
    }
    let camera = SceneCameraPose(position: WorldPosition(meters: [0,1.4,9])!, orientation: .identity)
    let view = try XCTUnwrap(SceneRenderView(identifier: id(1), previousCameraPose: camera,
      currentCameraPose: camera, projection: ScenePerspectiveProjection(verticalFieldOfViewRadians: 0.6,
        aspectRatio: 16.0/9, nearPlaneMeters: 0.1, farPlaneMeters: 80)!,
      worldOrigin: WorldPosition(meters: .zero)!, maximumAxisOffsetMeters: 80, visibilityMask: .max,
      directionalLight: SceneRenderDirectionalLight(directionTowardLight: simd_normalize([-0.55,0.75,0.38]),
        linearColor: [1,0.97,0.94], intensity: 2.1)))
    let budget = try XCTUnwrap(SceneRenderSnapshotBudget(maximumViews: 1, maximumInstances: 16,
                                                         maximumLogicalBytes: 65536))
    // A nearby lamp gives planar body panels a visible falloff across each face.
    let lamp = try XCTUnwrap(SceneLocalLight(identifier: id(200),
      position: WorldPosition(meters: [2,3,5])!, linearColor: [1,0.68,0.43],
      intensity: 9, rangeMeters: 9))
    let lights = try XCTUnwrap(SceneLocalLightSet([lamp]))
    var panel: Panel?
    var layer: CAMetalLayer?
    defer { panel?.orderOut(nil) }
    if ProcessInfo.processInfo.environment["MR_GRAPH_PREVIEW"] == "1" {
      _ = NSApplication.shared
      let area = try XCTUnwrap(NSScreen.main).visibleFrame
      let bounds = NSRect(x: area.maxX-332, y: area.minY+12, width: 320, height: 180)
      guard area.contains(bounds) else { throw Failure.unavailable }
      let window = Panel(contentRect: bounds, styleMask: [.borderless,.nonactivatingPanel],
                         backing: .buffered, defer: false)
      window.ignoresMouseEvents = true
      window.hidesOnDeactivate = false
      window.level = .floating
      window.hasShadow = false
      window.animationBehavior = .none
      let metal = CAMetalLayer()
      metal.device = device
      metal.pixelFormat = .bgra8Unorm_srgb
      metal.framebufferOnly = false
      metal.allowsNextDrawableTimeout = true
      let content = NSView(frame: NSRect(origin: .zero, size: bounds.size))
      content.layer = metal
      content.wantsLayer = true
      window.contentView = content
      panel = window
      layer = metal
    }
    let deadline = CACurrentMediaTime() + (panel == nil ? 30 : 4.8)
    panel?.orderFrontRegardless()
    var lastTime = 0.0
    func pump() throws {
      guard CACurrentMediaTime() < deadline else { throw Failure.timeout }
      if let panel, !panel.isVisible || panel.isKeyWindow || panel.isMainWindow { throw Failure.unavailable }
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
    }
    if let layer {
      layer.drawableSize = CGSize(width: 640, height: 360)
      let queue = try XCTUnwrap(device.makeCommandQueue())
      let time = try MarketPresentation.prime(layer, queue: queue, deadline: deadline, pump: pump)
      print("Graph startup clear timestamp (unmeasured)", time)
    }
    for (index, width) in [640,512,640].enumerated() {
      let height = width * 9 / 16
      let limit = try autoreleasepool {
        let probe = try SceneSnapshotRenderTargetSet(device: device, colorPixelFormat: .bgra8Unorm_srgb,
                                                     width: width, height: height)
        return max(probe.plannedHeapByteCount, probe.allocatedByteCount)
      }
      let ledger = try SceneSnapshotRenderTargetResidencyBudget(maximumByteCount: limit, sharedBudget: shared)
      try autoreleasepool {
        let scene = try XCTUnwrap(RenderSceneSnapshot(frameIdentifier: UInt64(index+1), interpolationAlpha: 1,
          views: [view], instances: instances, budget: budget, localLights: lights))
        let targets = try SceneSnapshotRenderTargetSet(device: device, colorPixelFormat: .bgra8Unorm_srgb,
          width: width, height: height, residencyBudget: ledger)
        XCTAssertEqual(shared.snapshot.liveLeaseCount,2)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
          width: width, height: height, mipmapped: false)
        desc.storageMode = .shared
        desc.usage = .renderTarget
        let output = try XCTUnwrap(device.makeTexture(descriptor: desc))
        func pixels() -> [UInt32] {
          var data = [UInt32](repeating: 0, count: width*height)
          data.withUnsafeMutableBytes {
            output.getBytes($0.baseAddress!, bytesPerRow: width*4, from: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0)
          }
          return data
        }
        let pass = targets.makeRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].storeAction = .store
        let direct = try renderer.beginFrame()
        defer { direct.abandon() }
        _ = try renderer.encode(snapshot: scene, viewIdentifier: id(1), layerMask: .max, pass: pass, frame: direct)
        try direct.submit()
        while direct.status != .completed {
          guard direct.status != .error else { throw Failure.gpu }
          try pump()
        }
        let reference = pixels()
        XCTAssertGreaterThan(Set(reference).count, 100)
        // Erase the reference before resolve so an omitted pass cannot pass parity.
        let blank = [UInt32](repeating: 0, count: width*height)
        blank.withUnsafeBytes {
          output.replace(region: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0,
                         withBytes: $0.baseAddress!, bytesPerRow: width*4)
        }
        let gate = try XCTUnwrap(device.makeSharedEvent())
        defer { gate.signaledValue = 1 }
        let frame = try renderer.beginFrame()
        defer { frame.abandon() }
        try frame.wait(for: gate, value: 1)
        try renderer.encodeScheduled(snapshot: scene, viewIdentifier: id(1), renderTargets: targets,
          pass: targets.makeRenderPassDescriptor(), frame: frame)
        try renderer.encodeResolve(renderTargets: targets, to: output, frame: frame)
        let stamp = MarketPresentation.Stamp()
        if let layer {
          layer.drawableSize = CGSize(width: width, height: height)
          CATransaction.flush()
          try pump()
          guard deadline - CACurrentMediaTime() > 1 else { throw Failure.timeout }
          let drawable = try XCTUnwrap(layer.nextDrawable())
          guard drawable.texture.width == width, drawable.texture.height == height else { throw Failure.unavailable }
          try frame.withBlitCommandEncoder { $0.copy(from: output, to: drawable.texture) }
          drawable.addPresentedHandler { stamp.record($0.presentedTime) }
          try frame.present(drawable)
        }
        try frame.submit()
        XCTAssertNotEqual(frame.status, .completed)
        // A different target owner has local room, but the upload owner
        // and the submitted generation occupy both shared slots.
        let other = try SceneSnapshotRenderTargetResidencyBudget(maximumByteCount:limit,sharedBudget:shared)
        let occupied = shared.snapshot
        XCTAssertThrowsError(try SceneSnapshotRenderTargetSet(device:device,colorPixelFormat:.bgra8Unorm_srgb,
          width:width/2,height:height/2,residencyBudget:other)) {
          XCTAssertEqual($0 as? SceneSnapshotRenderTargetError,.sharedResidencyBudgetExceeded)
        }
        XCTAssertEqual(shared.snapshot,occupied)
        XCTAssertEqual(other.reservedByteCount,0)
        XCTAssertThrowsError(try targets.resized(width: width/2, height: height/2)) {
          XCTAssertEqual($0 as? SceneSnapshotRenderTargetError, .residencyBudgetExceeded(limit: limit))
        }
        XCTAssertEqual(ledger.reservedByteCount, targets.allocatedByteCount)
        gate.signaledValue = 1
        while frame.status != .completed || (layer != nil && stamp.value == nil) {
          guard frame.status != .error else { throw Failure.gpu }
          try pump()
        }
        XCTAssertTrue(reference == pixels())
        if layer != nil {
          let time = try XCTUnwrap(stamp.value)
          XCTAssertTrue(time.isFinite && time > lastTime)
          lastTime = time
          print("Graph presented", index+1, width, time)
        }
      }
      XCTAssertEqual(ledger.reservedByteCount, 0)
      withExtendedLifetime(renderer) {
        XCTAssertEqual(shared.snapshot.currentEstimatedByteCount,ready.currentEstimatedByteCount)
        XCTAssertEqual(shared.snapshot.liveLeaseCount,1)
      }
      print("Graph parity", index+1, width, ledger.reservedByteCount)
    }
    if panel != nil { try pump() }
  }
  private enum Failure: Error { case unavailable, timeout, gpu }
}
