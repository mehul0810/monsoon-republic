import AegisPlatform
import CryptoKit
import AegisAssets
import AegisCore
import AegisMetal
import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SagarAmbulanceTests: XCTestCase {
  typealias V = SIMD3<Float>
  func load() throws -> (ParkedVehicle.Catalog, SceneMesh, SceneMesh) {
    let catalog = try ParkedVehicle.ambulance.load()
    let meshes = try ParkedVehicle.ambulance.meshes(catalog)
    return (catalog, meshes.body, meshes.wheel)
  }

  func contains(_ box: ParkedVehicle.Envelope, _ point: V) -> Bool {
    (0..<3).allSatisfy { point[$0] >= box.min[$0] - 0.0001 && point[$0] <= box.max[$0] + 0.0001 }
  }

  func testWheelGroundContactArchClearanceAndOverallEnvelope() throws {
    let (catalog, body, wheel) = try load()
    XCTAssertEqual(catalog.wheels.count, 4)
    XCTAssertEqual(Set(catalog.wheels.map(\.z)), [-1.57, 1.68])
    XCTAssertEqual(Set(catalog.wheels.map(\.x)), [-0.90, 0.90])
    XCTAssertTrue(body.vertices.allSatisfy { contains(catalog.clearanceBox, $0.position) })
    for center in catalog.wheels {
      let side: Float = center.x < 0 ? -1 : 1
      let points = wheel.vertices.map { $0.position * V(side,1,side) + center }
      XCTAssertTrue(points.allSatisfy { contains(catalog.contactBox, $0) })
      XCTAssertEqual(try XCTUnwrap(points.map(\.y).min()), 0, accuracy: 0.0001)
      XCTAssertEqual(try XCTUnwrap(points.map(\.y).max()), 2 * catalog.wheelRadius, accuracy: 0.0001)
      let arch = body.vertices.map(\.position).filter {
        $0.x * side > 0.96 && abs($0.z-center.z) < 0.001 && $0.y < 0.9
      }
      XCTAssertEqual(try XCTUnwrap(arch.map(\.y).min()) - 2 * catalog.wheelRadius, 0.054, accuracy: 0.001)
    }
    let all = body.vertices.map(\.position)
    for axis in 0..<3 {
      if axis != 1 {
        XCTAssertEqual(try XCTUnwrap(all.map { $0[axis] }.min()), catalog.clearanceBox.min[axis], accuracy: 0.002)
      }
      XCTAssertEqual(try XCTUnwrap(all.map { $0[axis] }.max()), catalog.clearanceBox.max[axis], accuracy: 0.002)
    }
  }

  func testParkedQuayBayFitsTheExistingDeckAndLeavesTheApproachFree() throws {
    let (catalog, _, _) = try load()
    let bay = catalog.parkedXZ, box = catalog.clearanceBox
    let low = bay + SIMD2(box.min.x,box.min.z), high = bay + SIMD2(box.max.x,box.max.z)
    let layout = try DistrictLayout.loadRegion()
    // Test the whole parking envelope against registered obstacles, including the quay lip.
    XCTAssertEqual(layout.buildings.filter { $0 == catalog.footprint }.count, 1)
    for obstacle in layout.buildings where obstacle != catalog.footprint {
      XCTAssertTrue(high.x < obstacle.lower.x || low.x > obstacle.upper.x ||
                    high.y < obstacle.lower.y || low.y > obstacle.upper.y)
    }
    XCTAssertGreaterThan(2170-high.x, 3, "Walking room to the marked loading lane")
    for i in 0...6 {
      for j in 0...12 {
        let p = low + (high-low) * SIMD2(Float(i)/6,Float(j)/12)
        XCTAssertTrue(RegionalAtlas.passable(p,radius:0.35))
        XCTAssertEqual(RegionalAtlas.surface(p),RegionalAtlas.berthDeck,accuracy:0.002)
      }
    }
  }

  func testPlayableWalkAndDriveContactAndRecovery() throws {
    var phases = Set<String>()
    try RegionalSurvey.serviceBay(DistrictLayout.loadRegion()) { state, label in
      XCTAssertEqual(state.scene.driving, label.hasPrefix("ambulance-drive-"))
      phases.insert(label)
    }
    XCTAssertEqual(phases, Set(["drive","walk"].flatMap { mode in
      ["day","wet-dusk","contact"].map { "ambulance-\(mode)-\($0)" }
    }))
  }

  /// Optional private contact sheet. The normal suite still validates both production mesh packs.
  func testMatchedVehicleViews() throws {
    guard let output = ProcessInfo.processInfo.environment["MR_AMBULANCE_REVIEW"] else {
      throw XCTSkip("Set MR_AMBULANCE_REVIEW to a fresh local directory to render the scale study.")
    }
    let export = try SmokeFrameExport(path:output)
    let (catalog, body, wheel) = try load()
    let car = try ["quarter-hatch","quarter-door","quarter-wheel"].map(DistrictDecoration.authoredMesh)
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    func id(_ n: Int) -> SceneRenderIdentifier { SceneRenderIdentifier(rawValue: UInt64(n))! }
    let floor = try XCTUnwrap(SceneMesh(vertices: [[-15,0,-15],[-15,0,15],[15,0,15],[15,0,-15]].map {
      SceneMesh.Vertex(position: $0, normal: [0,1,0], uv: .zero)
    }, indices:[0,1,2,0,2,3],linearColor:[0.20,0.22,0.22]))
    let meshes = [body,wheel]+car+[floor]
    func makeRenderer(_ floorMesh: SceneMesh, duplicate: Bool = false) throws -> SceneSnapshotRenderer {
      var table = meshes.enumerated().map { SceneRenderMesh(identifier:id($0.offset+1),mesh:$0.element) }
      table[5] = SceneRenderMesh(identifier: id(duplicate ? 1 : 6), mesh: floorMesh)
      return try SceneSnapshotRenderer(device: device, color: .bgra8Unorm_srgb, meshes: table)
    }
    let accent = try XCTUnwrap(SceneMesh(vertices: floor.vertices, indices: floor.indices,
                                         linearColor: [0.55,0.12,0.06]))
    var renderer = try makeRenderer(floor)
    var instances: [SceneRenderInstance] = []
    func place(_ mesh: Int, _ point: V, flip: Bool = false) {
      let pose = SceneRenderPose(position:WorldPosition(meters:SIMD3<Double>(point))!,
        orientation:flip ? SceneRenderOrientation(xyzw:[0,1,0,0])! : .identity, scale:[1,1,1])!
      instances.append(SceneRenderInstance(identifier:id(20+instances.count),entityIdentifier:id(100+instances.count),
        meshIdentifier:id(mesh),previousPose:pose,currentPose:pose,visibilityMask:.max))
    }
    let van: V = [-1.72,0,0], hatch: V = [1.72,0,0]
    place(1,van)
    for p in catalog.wheels { place(2,van+p,flip:p.x < 0) }
    place(3,hatch); place(4,hatch)
    for z: Float in [-1.26,1.26] {
      for side: Float in [-1,1] { place(5,hatch+[side*0.793,0.318,z],flip:side < 0) }
    }
    place(6,[0,-0.003,0])
    let width = 1280, height = 720
    func target(_ format: MTLPixelFormat) throws -> any MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:width,height:height,mipmapped:false)
      d.storageMode = format == .bgra8Unorm_srgb ? .shared : .private
      d.usage = .renderTarget
      return try XCTUnwrap(device.makeTexture(descriptor:d))
    }
    let color = try target(.bgra8Unorm_srgb), depth = try target(StreetRenderer.depthFormat)
    for (label,eye,focus) in [
      ("arrival",V(-6.5,2.20,-8.9),V(0,1.12,0)),
      ("front-scale",V(0,1.62,-9.8),V(0,1.15,0)),
      ("rear-step",V(-6.3,1.85,8.35),V(-0.55,1.15,0)),
      ("patient-side",V(-8.7,1.60,0.7),van+V(0,1.28,0))
    ] {
      let back = simd_normalize(eye-focus), right = simd_normalize(simd_cross(V(0,1,0),back))
      let rotation = simd_quatf(simd_float3x3(columns:(right,simd_cross(back,right),back)))
      let camera = SceneCameraPose(position:WorldPosition(meters:SIMD3<Double>(eye))!,
                                   orientation:SceneRenderOrientation(xyzw:rotation.vector)!)
      func makeView(_ origin: SIMD3<Double>) throws -> SceneRenderView {
        try XCTUnwrap(SceneRenderView(identifier:id(1),previousCameraPose:camera,currentCameraPose:camera,
        projection:ScenePerspectiveProjection(verticalFieldOfViewRadians:0.60,aspectRatio:Float(width)/Float(height),
          nearPlaneMeters:0.1,farPlaneMeters:80)!,worldOrigin:WorldPosition(meters:origin)!,
        maximumAxisOffsetMeters:80,visibilityMask:.max,
        directionalLight:SceneRenderDirectionalLight(directionTowardLight:simd_normalize(V(-0.55,0.75,-0.38)),linearColor:[1,0.97,0.94],intensity:2.1)))
      }
      var view = try makeView(.zero)
      let budget = try XCTUnwrap(SceneRenderSnapshotBudget(maximumViews: 1, maximumInstances: 16,
                                                          maximumLogicalBytes: 65536))
      var sequence: UInt64 = 0
      func makeSnapshot(_ objects: [SceneRenderInstance], _ lights: SceneLocalLightSet?) -> RenderSceneSnapshot? {
        sequence += 1
        return RenderSceneSnapshot(frameIdentifier: sequence, interpolationAlpha: 1, views: [view],
                                   instances: objects, budget: budget, localLights: lights)
      }
      func readPixels() -> [UInt32] {
        var pixels=[UInt32](repeating:0,count:width*height)
        pixels.withUnsafeMutableBytes {
          color.getBytes($0.baseAddress!,bytesPerRow:width*4,from:MTLRegionMake2D(0,0,width,height),mipmapLevel:0)
        }
        return pixels
      }
      func draw(_ lights: [SceneLocalLight]) throws -> [UInt32] {
        let set = try XCTUnwrap(SceneLocalLightSet(lights))
        let snapshot = try XCTUnwrap(makeSnapshot(instances, set))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture=color; pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor=MTLClearColor(red:0.27,green:0.32,blue:0.36,alpha:1)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture=depth; pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth=1; pass.depthAttachment.storeAction = .dontCare
        let frame = try renderer.beginFrame()
        defer { frame.abandon() }
        let stats = try renderer.encode(snapshot:snapshot,viewIdentifier:id(1),layerMask:.max,pass:pass,frame:frame)
        try frame.submit()
        try frame.waitUntilCompleted()
        XCTAssertEqual(frame.status,.completed,frame.error?.localizedDescription ?? "")
        XCTAssertEqual(stats.submittedInstances,instances.count)
        let pixels = readPixels()
        XCTAssertGreaterThan(Set(pixels).count,100)
        XCTAssertEqual(stats.submittedLocalLights, lights.count)
        return pixels
      }

      let pixels = try draw([])
      // Session-only selection. No receipt is persisted or enabled for normal play.
      try autoreleasepool {
        let targets = try SceneSnapshotRenderTargetSet(device: device, colorPixelFormat: color.pixelFormat,
                                                       width: width, height: height)
        func scheduled() throws -> [UInt32] {
          let frame = try renderer.beginFrame()
          defer { frame.abandon() }
          let pass = targets.makeRenderPassDescriptor(clearColor: MTLClearColorMake(0.27,0.32,0.36,1))
          try renderer.encodeScheduled(snapshot: XCTUnwrap(makeSnapshot(instances, nil)),
            viewIdentifier: id(1), renderTargets: targets, pass: pass, frame: frame)
          try renderer.encodeResolve(renderTargets: targets, to: color, frame: frame)
          try frame.submit()
          try frame.waitUntilCompleted()
          XCTAssertEqual(frame.status, .completed)
          let output = readPixels()
          XCTAssertGreaterThan(Set(output).count, 100)
          return output
        }
        func measure(_ render: () throws -> [UInt32]) throws -> Double {
          let start = DispatchTime.now().uptimeNanoseconds
          let result = try render()
          let duration = DispatchTime.now().uptimeNanoseconds - start
          XCTAssertTrue(result == pixels)
          XCTAssertGreaterThan(duration, 0)
          return Double(duration) / 1e6
        }
        let directMS = try measure { try draw([]) }
        let scheduledMS = try measure(scheduled)
        let revision = "372511fa895abc6aeac4bebdc54c1cd5635c143f"
        let workload = pixels.withUnsafeBytes {
          SHA256.hash(data: Data($0)).map { String(format: "%02x", $0) }.joined()
        }
        let scope = "metal-\(device.registryID)-\(ProcessInfo.processInfo.operatingSystemVersionString)"
        let receipt = try XCTUnwrap(TechniqueCatalog.Measurement(engineRevision: revision,
          workloadID: workload, hardwareScopeID: scope, cost: scheduledMS, benefit: directMS / scheduledMS))
        for trial in ["missing","stale","workload","device","matched"] {
          let env = NativeHardwareReport.graphicsEnvironment(device: device,
            engineRevision: trial == "stale" ? "stale" : revision,
            workloadID: trial == "workload" ? "other" : workload,
            hardwareScopeID: trial == "device" ? "other" : scope)
          let document = TechniqueCatalog.RegistryDocument(techniques: [
            .init(id: "scheduled", qualification: .qualified,
                  qualificationEvidence: trial == "missing" ? nil : receipt, fallbackID: "direct"),
            .init(id: "direct", qualification: .experimental)
          ])
          let catalog = try TechniqueCatalog.loadRegistry(from: JSONEncoder().encode(document))
          let choice = catalog.select(preferences: ["scheduled"], explicitOptIn: ["direct"], environment: env)
          XCTAssertEqual(choice.selectedID, trial == "matched" ? "scheduled" : "direct")
          XCTAssertEqual(choice.rejections, trial == "matched" ? [] : [.missingOrStaleEvidence("scheduled")])
          let rendered = try choice.selectedID == "scheduled" ? scheduled() : draw([])
          XCTAssertTrue(rendered == pixels)
          print("Vehicle selector", label, trial, choice.selectedID ?? "none", directMS, scheduledMS)
        }
      }
      if label == "front-scale" {
        // Reuse the same material value and mesh-local handle on adjacent deck panels.
        let concrete = floor.materials[0]
        let paint = accent.materials[0]
        XCTAssertEqual(concrete.handle, paint.handle)
        let stripe = try XCTUnwrap(SceneMesh.Material(handle: .init(rawValue: 7),
                                                      linearColor: [0.63,0.51,0.15]))
        func panel(_ x: Float, _ finish: SceneMesh.Material) throws -> SceneMesh {
          let vertices = [x, x+14, x+15].flatMap { a in
            [Float(-15), Float(15)].map { z in
              SceneMesh.Vertex(position: [a,0,z], normal: [0,1,0], uv: .zero)
            }
          }
          let parts = [try XCTUnwrap(SceneMesh.Submesh(indexRange: 0..<6, material: finish.handle)),
                       try XCTUnwrap(SceneMesh.Submesh(indexRange: 6..<12, material: stripe.handle))]
          return try XCTUnwrap(SceneMesh(vertices: vertices, indices: [0,1,3,0,3,2,2,3,5,2,5,4],
                                         materials: [finish, stripe], submeshes: parts))
        }
        let left = try panel(-15, concrete), right = try panel(0, concrete)
        func deck(_ first: SceneMesh, _ second: SceneMesh) throws -> SceneSnapshotRenderer {
          let list = Array(meshes.prefix(5)) + [first, second]
          return try SceneSnapshotRenderer(device: device, color: color.pixelFormat,
            meshes: list.enumerated().map { SceneRenderMesh(identifier: id($0.offset+1), mesh: $0.element) })
        }
        place(7,[0,-0.003,0])
        renderer = try deck(left, right)
        let baseline = try draw([])
        renderer = try deck(left, panel(0, paint))
        let control = try draw([])
        renderer = try deck(left, right)
        let next = try deck(panel(-15, paint), right)
        let fence = try XCTUnwrap(device.makeSharedEvent())
        defer { fence.signaledValue = 1 }
        let held = try renderer.beginFrame()
        defer { held.abandon() }
        try held.wait(for: fence, value: 1)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.27,0.32,0.36,1)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        _ = try renderer.encode(snapshot: XCTUnwrap(makeSnapshot(instances, nil)), viewIdentifier: id(1),
                                layerMask: .max, pass: pass, frame: held)
        try held.submit()
        XCTAssertNotEqual(held.status, .completed)
        XCTAssertNil(SceneMesh(vertices: left.vertices, indices: left.indices,
                               materials: [concrete], submeshes: left.submeshes))
        renderer = next
        fence.signaledValue = 1
        try held.waitUntilCompleted()
        XCTAssertEqual(held.status, .completed)
        XCTAssertTrue(readPixels() == baseline)
        let updated = try draw([])
        let firstMask = Set(baseline.indices.filter { baseline[$0] != updated[$0] })
        let secondMask = Set(baseline.indices.filter { baseline[$0] != control[$0] })
        XCTAssertGreaterThanOrEqual(firstMask.count, 100)
        XCTAssertGreaterThanOrEqual(secondMask.count, 100)
        XCTAssertTrue(firstMask.isDisjoint(with: secondMask))
        print("Material controls", firstMask.count, secondMask.count, firstMask.intersection(secondMask).count)
        renderer = try deck(left, right)
        XCTAssertTrue(try draw([]) == baseline)
        instances.removeLast()
        renderer = try makeRenderer(floor)
      }
      let replacement = try makeRenderer(accent)
      // Fund one device-sized generation. The half-size replacement fits alone.
      let limit = try autoreleasepool {
        let probe = try SceneSnapshotRenderTargetSet(device: device, colorPixelFormat: color.pixelFormat,
                                                     width: width, height: height)
        return max(probe.plannedHeapByteCount, probe.allocatedByteCount)
      }
      let shared = ResourceResidencyBudget(limits: try XCTUnwrap(.init(
        maximumDecodePeakEstimatedBytes: 0, maximumStagingEstimatedBytes: 0,
        maximumResidentEstimatedBytes: limit, maximumInFlightRetirementEstimatedBytes: 0,
        maximumTotalEstimatedBytes: limit, maximumTotalLogicalBytes: limit,
        maximumLiveLeaseCount: 8)))
      let ledger = try SceneSnapshotRenderTargetResidencyBudget(maximumByteCount: 2 * limit,
                                                               sharedBudget: shared)
      try autoreleasepool {
        let old = try SceneSnapshotRenderTargetSet(device: device, colorPixelFormat: color.pixelFormat,
          width: width, height: height, residencyBudget: ledger)
        let gate = try XCTUnwrap(device.makeSharedEvent())
        defer { gate.signaledValue = 1 }
        for held in [true, false] {
          if !held {
            let changed = try draw([])
            let count = zip(changed, pixels).filter { $0 != $1 }.count
            print("Replacement", label, count)
            XCTAssertGreaterThanOrEqual(count, 100)
            renderer = try makeRenderer(floor)
          }
          let frame = try renderer.beginFrame()
          defer { frame.abandon() }
          if held { try frame.wait(for: gate, value: 1) }
          let pass = old.makeRenderPassDescriptor(clearColor: MTLClearColorMake(0.27,0.32,0.36,1))
          try renderer.encodeScheduled(snapshot: XCTUnwrap(makeSnapshot(instances, nil)),
            viewIdentifier: id(1), renderTargets: old, pass: pass, frame: frame)
          try renderer.encodeResolve(renderTargets: old, to: color, frame: frame)
          try frame.submit()
          if held {
            XCTAssertNotEqual(frame.status, .completed)
            XCTAssertThrowsError(try old.resized(width: width/2, height: height/2)) {
              XCTAssertEqual($0 as? SceneSnapshotRenderTargetError, .sharedResidencyBudgetExceeded)
            }
            XCTAssertEqual(ledger.reservedByteCount, old.allocatedByteCount)
            XCTAssertEqual(shared.snapshot.currentEstimatedByteCount, old.allocatedByteCount)
            XCTAssertThrowsError(try makeRenderer(accent, duplicate: true))
            renderer = replacement
            gate.signaledValue = 1
          }
          try frame.waitUntilCompleted()
          XCTAssertEqual(frame.status, .completed)
          XCTAssertTrue(readPixels() == pixels, "Scheduled output mismatch in \(label), held=\(held)")
        }
      }
      XCTAssertEqual(ledger.reservedByteCount, 0)
      XCTAssertEqual(shared.snapshot.currentEstimatedByteCount, 0)
      try autoreleasepool {
        let retry = try SceneSnapshotRenderTargetSet(device: device, colorPixelFormat: color.pixelFormat,
          width: width/2, height: height/2, residencyBudget: ledger)
        XCTAssertEqual(ledger.reservedByteCount, retry.allocatedByteCount)
        XCTAssertGreaterThan(retry.allocatedByteCount, 0)
      }
      XCTAssertEqual(ledger.reservedByteCount, 0)
      XCTAssertEqual(shared.snapshot.currentEstimatedByteCount, 0)
      print("Target recovery", label, limit, ledger.reservedByteCount)
      let cone = try XCTUnwrap(SceneSpotCone(direction: [0,-1,0], innerCosine: 0.9, outerCosine: 0.55))
      let emitters = try (0...SceneLocalLightSet.maximumLightsPerView).map { index in
        try XCTUnwrap(SceneLocalLight(identifier: id(200 + index),
          position: WorldPosition(meters: [-1.72,4,0])!,
          linearColor: index == 0 ? [1,0,0] : (index == 31 ? [0,0,1] : [0,1,0]), intensity: 8, rangeMeters: 12,
          spotCone: index == 1 ? cone : nil))
      }
      for light in emitters.prefix(2) {
        let lit = try draw([light])
        let changed = zip(pixels, lit).reduce(0) { count, pair in
          count + (pair.0 == pair.1 ? 0 : 1)
        }
        XCTAssertGreaterThanOrEqual(changed, 100, label)
      }
      let full = Array(emitters.prefix(SceneLocalLightSet.maximumLightsPerView))
      let partial = try draw(Array(full.dropLast()))
      let reference = try draw(full)
      let lastSlot = zip(reference, partial).filter { $0 != $1 }.count
      print("Final emitter", label, lastSlot)
      XCTAssertGreaterThanOrEqual(lastSlot, 100)
      XCTAssertGreaterThanOrEqual(zip(reference, pixels).filter { $0 != $1 }.count, 100)
      view = try makeView([1,0,-1])
      let selected = try XCTUnwrap(SceneLocalLightSet(Array(full.reversed()))?.selected(in: view, maximumLights: 32))
      XCTAssertEqual(selected.map { $0.light.identifier }, full.map { $0.identifier })
      XCTAssertTrue(selected.allSatisfy { $0.localPosition == V(-2.72,4,1) })
      let rebased = try draw(Array(full.reversed()))
      let differences = zip(reference, rebased).filter { $0 != $1 }.count
      print("Rebase", label, differences)
      XCTAssertLessThanOrEqual(differences, width * height / 100)
      view = try makeView(.zero)
      XCTAssertNil(makeSnapshot(instances + [instances[0]], nil))
      let overflow = try XCTUnwrap(SceneLocalLightSet(emitters))
      XCTAssertNil(makeSnapshot(instances, overflow))
      let recovered = try draw([])
      XCTAssertTrue(recovered == pixels, "Stale geometry or local light after rejection in \(label)")
      try export.write(pixels,width:width,height:height,name:label + ".png")
    }
  }
}
