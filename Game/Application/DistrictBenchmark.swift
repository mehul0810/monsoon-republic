import AegisCore
import AegisMetal
import Foundation
import Metal
import MonsoonMissions
import MonsoonWorld

enum DistrictBenchmark {
    enum Failure: Error {
        case missingRoom, missingLight, route, allocation, render, readback, timing
        case camera(StreetCameraStatus)
    }

    /// The existing acceptance route, with one snapshot for every fixed simulation step.
    static func route(layout: StreetLayout) throws -> [SceneSnapshot] {
        guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else { throw Failure.missingRoom }
        var objective = StreetRouteObjective(room: room, marker: layout.goal)
        var simulation = StreetSimulation(layout: layout)
        var snapshots: [SceneSnapshot] = []
        func advance(_ count: Int, _ controls: Controls) {
            for _ in 0..<count {
                simulation.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
                objective.advance(simulation.snapshot)
                snapshots.append(simulation.snapshot)
            }
        }
        advance(45, Controls(steer: 1))
        advance(235, Controls(throttle: 1))
        guard objective.stage == .driveToMarker else { throw Failure.route }
        advance(235, Controls(throttle: -1))
        advance(45, Controls(steer: -1))
        advance(45, Controls(throttle: 1))
        advance(1, Controls(interact: true))
        guard simulation.snapshot.driving, objective.stage == .driveToMarker else { throw Failure.route }
        advance(320, Controls(throttle: 1))
        guard objective.stage == .complete, snapshots.last?.goalReached == true else { throw Failure.route }
        return snapshots
    }

    static func run(layout: StreetLayout, decoration: SceneMesh, pointLight: ScenePointLight?,
                    cameraOccluders: CameraOccluders, cameraContinuity: StreetCameraContinuityOptions,
                    width: Int, height: Int) throws {
        guard let pointLight else { throw Failure.missingLight }
        let snapshots = try route(layout: layout)
        let renderer = try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout, decoration: decoration,
                                          pointLight: pointLight, cameraOccluders: cameraOccluders,
                                          cameraContinuity: cameraContinuity)
        let device = renderer.device
        let profile = RenderDeviceProfile(device: device)
        let budget = 128 * 1024 * 1024
        guard let plan = OffscreenFramePlan(width: width, height: height,
                                            maximumBufferBytes: profile.maximumBufferBytes, budgetBytes: budget)
        else { throw Failure.allocation }
        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
                                                                  width: width, height: height, mipmapped: false)
        colorDesc.usage = .renderTarget
        colorDesc.storageMode = .private
        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StreetRenderer.depthFormat,
                                                                  width: width, height: height, mipmapped: false)
        depthDesc.usage = .renderTarget
        depthDesc.storageMode = .private
        guard let color = device.makeTexture(descriptor: colorDesc),
              let depth = device.makeTexture(descriptor: depthDesc),
              let readback = device.makeBuffer(length: plan.readbackBytes, options: .storageModeShared)
        else { throw Failure.allocation }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = StreetRenderer.sky
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1

        func render(_ snapshot: SceneSnapshot, readPixels: Bool) throws -> (Double, Double, Double, StreetCameraStatus) {
            let start = ProcessInfo.processInfo.systemUptime
            guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.render }
            guard renderer.encode(scene: snapshot, aspect: Float(width) / Float(height), pass: pass, command: command,
                                  elapsed: Float(StreetSimulation.fixedStep)) else { throw Failure.camera(renderer.cameraStatus) }
            let status = renderer.cameraStatus
            if readPixels {
                guard let blit = command.makeBlitCommandEncoder() else {
                    command.commit()
                    command.waitUntilCompleted()
                    throw Failure.render
                }
                blit.copy(from: color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: 0, y: 0, z: 0),
                          sourceSize: .init(width: width, height: height, depth: 1), to: readback,
                          destinationOffset: 0, destinationBytesPerRow: plan.readbackStride,
                          destinationBytesPerImage: plan.readbackBytes)
                blit.endEncoding()
            }
            command.commit()
            let submitted = ProcessInfo.processInfo.systemUptime
            command.waitUntilCompleted()
            let finished = ProcessInfo.processInfo.systemUptime
            guard command.status == .completed else { throw Failure.render }
            switch status {
            case .tracking, .driving, .blocked: break
            default: throw Failure.camera(status)
            }
            let gpu = (command.gpuEndTime - command.gpuStartTime) * 1000
            guard gpu.isFinite, gpu > 0 else { throw Failure.timing }
            return ((submitted - start) * 1000, gpu, (finished - start) * 1000, status)
        }
        func sampledPixels() -> [UInt32] {
            let pixels = readback.contents().assumingMemoryBound(to: UInt32.self)
            return (0..<20).flatMap { y in
                (0..<30).map { x in pixels[((2 * y + 1) * height / 40) * (plan.readbackStride / 4)
                                             + (2 * x + 1) * width / 60] }
            }
        }
        renderer.resetCamera()
        _ = try render(snapshots[1], readPixels: true)
        let first = sampledPixels()
        renderer.resetCamera()
        _ = try render(snapshots[snapshots.count - 1], readPixels: true)
        let last = sampledPixels()
        guard Set(first).count > 24, Set(last).count > 24,
              zip(first, last).filter({ $0 != $1 }).count > 100 else { throw Failure.readback }
        renderer.resetCamera()
        for frame in snapshots.prefix(10) { _ = try render(frame, readPixels: false) }
        renderer.resetCamera()
        var previousDriving: Bool?
        var blockedVisible = 0, blockedHidden = 0
        var cpu: [Double] = [], gpu: [Double] = [], wall: [Double] = []
        cpu.reserveCapacity(snapshots.count / 2); gpu.reserveCapacity(snapshots.count / 2); wall.reserveCapacity(snapshots.count / 2)
        for (index, frame) in snapshots.enumerated() {
            if let previousDriving, previousDriving != frame.driving { renderer.resetCamera() }
            previousDriving = frame.driving
            let sample = try render(frame, readPixels: false)
            if case .blocked(let visible) = sample.3 {
                if visible { blockedVisible += 1 } else { blockedHidden += 1 }
            }
            if (index + 1).isMultiple(of: 2) {
                cpu.append(sample.0); gpu.append(sample.1); wall.append(sample.2)
            }
        }
        func report(_ label: String, _ values: [Double]) throws {
            guard let stats = FrameStatistics(milliseconds: values, budget: 1000.0 / 60.0) else { throw Failure.timing }
            print(String(format: "%@: p50 %.3f ms | p95 %.3f | p99 %.3f | max %.3f | over 16.667 ms: %d/%d",
                         label, stats.medianMilliseconds, stats.p95Milliseconds, stats.p99Milliseconds,
                         stats.maxMilliseconds, stats.overBudget, stats.count))
        }
        print("Monsoon serial offscreen benchmark | \(device.name) | render target \(color.width)×\(color.height)")
        print("Route: room → car → marker; \(cpu.count) timed frames, 30 samples per simulated second; camera updated at 60 Hz; 10 warmup frames.")
        print("Estimated target and readback allocation: \(plan.estimatedTotalBytes) bytes (cap \(budget)).")
        print("First and last frame readback: nonempty and distinct.")
        print("Camera continuity enabled; blocked: \(blockedVisible) frames with proxy samples visible, \(blockedHidden) hidden.")
        try report("CPU encode + submit", cpu)
        try report("GPU command time", gpu)
        try report("CPU encode + submit + GPU wait", wall)
        print("Serial offscreen timings only: not display cadence, an interactive playtest, or a 4K performance claim.")
    }
}
