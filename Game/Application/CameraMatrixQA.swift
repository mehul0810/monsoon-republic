import AegisCore
import AegisMetal
import Foundation
import Metal
import MonsoonWorld
import MonsoonMissions

/// Offscreen camera scenarios; the original centered doorway diagnostic remains independent.
enum CameraMatrixQA {
    enum Route: String, CaseIterable { case offsetLow, offsetHigh, pauseReverse, turnExit, turnExitObjective }
    enum Failure: Error { case missingRoom, missingLight, route(Route), visibility(Route), trace(Route), resources, render }

    /// First and last blocked samples are endpoints, not a claim of a contiguous span.
    struct BlockedPhases {
        struct Samples {
            var count: Int
            let first: Int
            var last: Int
            let start: SIMD2<Float>
            var end: SIMD2<Float>
        }
        private(set) var phases: [String: Samples] = [:]

        mutating func record(phase: String, step: Int, position: SIMD2<Float>) {
            if var samples = phases[phase] {
                samples.count += 1; samples.last = step; samples.end = position
                phases[phase] = samples
            } else {
                phases[phase] = Samples(count: 1, first: step, last: step, start: position, end: position)
            }
        }
    }

    /// Fixed samples include both held and tracking views; they do not select by outcome.
    static func coverageSample(phase: String, step: Int) -> Bool {
        switch phase {
        case "entry": return [180, 205].contains(step)
        case "pivot": return [1, 29, 30, 60, 90].contains(step)
        case "exit": return [20, 80, 150, 205].contains(step)
        case "turnBack": return [1, 45].contains(step)
        case "approach": return [1, 11, 12, 30].contains(step)
        default: return false
        }
    }

    /// Drives the public simulation controls; it does not synthesize native keyboard events.
    static func traverse(_ route: Route, layout: StreetLayout,
                         observe: (SceneSnapshot, StreetRouteObjective.Stage, String, Int, Bool) throws -> Void) throws {
        guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else { throw Failure.missingRoom }
        var simulation = StreetSimulation(layout: layout)
        var objective = StreetRouteObjective(room: room, marker: layout.goal)
        try observe(simulation.snapshot, objective.stage, "initial", 0, true)
        func move(_ phase: String, _ count: Int, _ controls: Controls) throws {
            for step in 1...count {
                simulation.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
                objective.advance(simulation.snapshot)
                try observe(simulation.snapshot, objective.stage, phase, step, false)
            }
        }
        if route == .offsetLow { try move("offset", 10, Controls(throttle: 1)) }
        if route == .offsetHigh { try move("offset", 10, Controls(throttle: -1)) }
        try move("turn", 45, Controls(steer: 1))
        switch route {
        case .pauseReverse:
            try move("entryFirst", 194, Controls(throttle: 1))
            try move("pause", 60, Controls())
            try move("reverse", 60, Controls(throttle: -1))
            try move("entryAgain", 101, Controls(throttle: 1))
            guard room.bounds.contains(simulation.snapshot.player.position, margin: -0.4) else { throw Failure.route(route) }
            try move("exit", 235, Controls(throttle: -1))
            try move("turnBack", 45, Controls(steer: -1))
        case .turnExit, .turnExitObjective:
            // Keep the original shallow pivot as its own baseline. The new route
            // crosses the actual mission threshold before turning around.
            let entrySteps = route == .turnExit ? 200 : 205
            try move("entry", entrySteps, Controls(throttle: 1))
            guard room.bounds.contains(simulation.snapshot.player.position, margin: -0.4),
                  route != .turnExitObjective || objective.stage == .driveToMarker else { throw Failure.route(route) }
            try move("pivot", 90, Controls(steer: -1))
            try move("exit", entrySteps, Controls(throttle: 1))
            try move("turnBack", 45, Controls(steer: 1))
        case .offsetLow, .offsetHigh:
            try move("entry", 235, Controls(throttle: 1))
            guard room.bounds.contains(simulation.snapshot.player.position, margin: -0.4) else { throw Failure.route(route) }
            try move("exit", 235, Controls(throttle: -1))
            try move("turnBack", 45, Controls(steer: -1))
        }
        guard !room.bounds.contains(simulation.snapshot.player.position) else { throw Failure.route(route) }
        try move("approach", 65, Controls(throttle: 1))
        try move("vehicle", 1, Controls(interact: true))
        guard simulation.snapshot.driving else { throw Failure.route(route) }
        try move("drive", 30, Controls(throttle: 1))
        guard route != .turnExitObjective || objective.stage == .driveToMarker else { throw Failure.route(route) }
        simulation = StreetSimulation(layout: layout)
        objective.reset()
        try observe(simulation.snapshot, objective.stage, "reset", 0, true)
    }

    static func run(layout: StreetLayout, decoration: SceneMesh, pointLight: ScenePointLight?,
                    cameraOccluders: CameraOccluders, cameraContinuity: StreetCameraContinuityOptions,
                    export: SmokeFrameExport?, trace: Bool = false, coverage: Bool = false) throws {
        guard let pointLight else { throw Failure.missingLight }
        let width = 512, height = 288
        let options = StreetCameraContinuityOptions(proxy: cameraContinuity.proxy,
                                                    anticipation: cameraContinuity.anticipation,
                                                    speed: cameraContinuity.speed, diagnosticsEnabled: trace)
        let renderer = try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout, decoration: decoration,
                                          pointLight: pointLight, cameraOccluders: cameraOccluders,
                                          cameraContinuity: options, enableMotionDiagnostics: coverage)
        let motion: StreetMotionDiagnostic? = coverage ? try renderer.makeMotionDiagnostic(width: width, height: height) : nil
        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
                                                                  width: width, height: height, mipmapped: false)
        colorDesc.usage = .renderTarget; colorDesc.storageMode = .shared
        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StreetRenderer.depthFormat,
                                                                  width: width, height: height, mipmapped: false)
        depthDesc.usage = .renderTarget; depthDesc.storageMode = .private
        guard let color = renderer.device.makeTexture(descriptor: colorDesc),
              let depth = renderer.device.makeTexture(descriptor: depthDesc) else { throw Failure.resources }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = StreetRenderer.sky
        pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1

        if trace {
            for (index, wall) in layout.pedestrianObstacles.enumerated() {
                print("TRACE|wall|\(index)|\(wall.lower)|\(wall.upper)")
            }
        }
        var exportedFrames: [RouteFrameManifest.Frame] = []
        for route in (coverage ? [Route.turnExitObjective] : Route.allCases) {
            var previousPixels: [UInt32]?, previousDriving: Bool?
            var visibleBlocked = 0, hiddenBlocked = 0, noFrame = 0, frames = 0
            var resets = 0, vehicleTransitions = 0
            var firstHidden: String?
            var maxDifference = 0.0, peakPhase = "", peakStep = 0
            var savedHidden = false
            var lastHeldPixels: [UInt32]?
            var sequenceIndex = 0
            var phaseBlocks = BlockedPhases()
            try traverse(route, layout: layout) { scene, objectiveStage, phase, step, reset in
                let currentIndex = sequenceIndex
                sequenceIndex += 1
                if route == .turnExitObjective && ((phase == "pivot" && step == 1) ||
                    phase == "vehicle" || phase == "reset") {
                    print("\(route.rawValue): \(phase) step \(step), objective \(objectiveStage)")
                }
                let modeChanged = previousDriving != nil && previousDriving != scene.driving
                let event = RouteFrameManifest.event(phase: phase, reset: reset, modeChanged: modeChanged)
                func frameMetadata(file: String) -> RouteFrameManifest.Frame {
                    RouteFrameManifest.Frame(file: file, route: route.rawValue, phase: phase, phaseStep: step,
                                             sequenceIndex: currentIndex, event: event, objective: objectiveStage,
                                             scene: scene)
                }
                if reset || modeChanged { renderer.resetCamera(); previousPixels = nil }
                if reset && phase == "reset" { resets += 1 }
                else if !reset && modeChanged { vehicleTransitions += 1 }
                previousDriving = scene.driving
                guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.resources }
                let encoded = renderer.encode(scene: scene, aspect: Float(width) / Float(height), pass: pass,
                                              command: command, elapsed: Float(StreetSimulation.fixedStep),
                                              motionDiagnostic: motion)
                let status = renderer.cameraStatus
                guard encoded else {
                    noFrame += 1
                    if noFrame == 1 { print("\(route.rawValue): no frame at \(phase) step \(step): \(status)") }
                    previousPixels = nil
                    return
                }
                command.commit(); command.waitUntilCompleted()
                guard command.status == .completed else { throw Failure.render }
                if let motion, !motion.finishPending() { throw Failure.render }
                if coverage && coverageSample(phase: phase, step: step) {
                    guard let matrix = motion?.completedFrame?.currentViewProjection else { throw Failure.render }
                    let anchor = SIMD3(scene.player.position.x, 0, scene.player.position.y)
                    if let box = ProxyCoverage.project(matrix: matrix, anchor: anchor, proxy: cameraContinuity.proxy,
                                                       width: width, height: height) {
                        print(String(format: "COVERAGE|%@|%d|%@|rect=%.2f,%.2f,%.2f,%.2f|proxyHeight=%.2f|proxyRectArea=%.4f%%|proxyMargin=%.4f%%",
                                     phase, step, String(describing: status), box.left, box.top, box.right, box.bottom,
                                     box.bottom - box.top, box.visibleRectangleFraction * 100, box.borderMarginFraction * 100))
                    } else {
                        print("COVERAGE|\(phase)|\(step)|\(status)|projection unavailable (near/far or invalid)")
                    }
                }
                frames += 1
                var isHidden = false
                if case .blocked(let visible) = status {
                    if trace && route == .turnExitObjective {
                        guard let diagnostic = renderer.cameraDiagnostic, let hold = diagnostic.hold,
                              hold.proxySamplesVisible == visible else { throw Failure.trace(route) }
                        print("TRACE|\(phase)|\(step)|hold|\(hold.eye)|\(hold.target)|\(visible)|omitted=\(diagnostic.omittedRejections)")
                        for rejection in diagnostic.rejections {
                            print("TRACE|\(phase)|\(step)|reject|\(rejection.stage)|\(rejection.reason)|\(rejection.eye)|\(rejection.target)")
                        }
                    }
                    phaseBlocks.record(phase: phase, step: step, position: scene.player.position)
                    if visible { visibleBlocked += 1 } else {
                        hiddenBlocked += 1; isHidden = true
                        if firstHidden == nil {
                            firstHidden = "\(phase) step \(step), player \(scene.player.position), heading \(scene.player.heading)"
                        }
                    }
                }
                var pixels = [UInt32](repeating: 0, count: width * height)
                pixels.withUnsafeMutableBytes {
                    color.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                                   from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                }
                if trace && route == .turnExitObjective, case .blocked = status { lastHeldPixels = pixels }
                if let previousPixels, !scene.driving,
                   let difference = DoorwayFrameComparison.difference(previousPixels, pixels), difference > maxDifference {
                    maxDifference = difference; peakPhase = phase; peakStep = step
                }
                if let export {
                    let selected = (phase == "entry" && [194, 200, 205, 235].contains(step)) ||
                        (phase == "entryFirst" && step == 194) || (phase == "entryAgain" && step == 101) ||
                        (phase == "pivot" && [28, 29, 30, 31, 32, 33, 45, 75, 90].contains(step)) ||
                        (phase == "exit" && [20, 80].contains(step)) || phase == "vehicle" || phase == "reset"
                    if selected || (coverage && coverageSample(phase: phase, step: step)) || (isHidden && !savedHidden) {
                        let name = "\(route.rawValue)-\(phase)-\(step).png"
                        try export.write(pixels, width: width, height: height, name: name)
                        if !trace && !coverage { exportedFrames.append(frameMetadata(file: name)) }
                        if isHidden { savedHidden = true }
                    }
                }
                previousPixels = pixels
            }
            guard frames > 0 else { throw Failure.render }
            print(String(format: "%@: max adjacent RGB difference %.6f at %@ step %d; blocked visible %d, hidden %d; no-frame %d; excluded %d vehicle transitions and %d resets",
                         route.rawValue, maxDifference, peakPhase, peakStep, visibleBlocked, hiddenBlocked, noFrame,
                         vehicleTransitions, resets))
            for phase in phaseBlocks.phases.keys.sorted() {
                guard let samples = phaseBlocks.phases[phase] else { continue }
                print("\(route.rawValue): blocked \(phase): \(samples.count) samples, first/last steps \(samples.first)/\(samples.last), player \(samples.start)/\(samples.end)")
            }
            if let firstHidden { print("\(route.rawValue): first hidden proxy samples at \(firstHidden)") }
            if trace, let export, let lastHeldPixels {
                try export.write(lastHeldPixels, width: width, height: height, name: "\(route.rawValue)-last-held.png")
            }
            // Only the new regression gates on rejected frames and sampled visibility;
            // blocked-but-visible states and image differences still require review.
            if route == .turnExitObjective && (hiddenBlocked != 0 || noFrame != 0) {
                throw Failure.visibility(route)
            }
        }
        if let export {
            if !trace && !coverage {
                try RouteFrameManifest(layout: layout, frames: exportedFrames).write(to: export.directory)
                print("Selected frames and route-frames.json saved to \(export.directory.path).")
            } else {
                print("Selected frames saved to \(export.directory.path).")
            }
        }
        print("Offscreen simulation diagnostic only; eye positions and native keyboard behavior require separate verification.")
    }
}
