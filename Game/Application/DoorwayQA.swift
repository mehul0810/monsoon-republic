import AegisCore
import AegisMetal
import Foundation
import Metal
import MonsoonWorld

/// A visual warning heuristic, not a camera-distance or player-visibility measurement.
enum DoorwayFrameComparison {
    enum Event: Equatable { case continuous, reset, vehicleTransition }
    static let warningThreshold = 0.10

    static func event(previousDriving: Bool, driving: Bool, reset: Bool) -> Event {
        if reset { return .reset }
        return previousDriving == driving ? .continuous : .vehicleTransition
    }

    /// Mean absolute RGB difference, normalized to 0...1; alpha is intentionally ignored.
    static func difference(_ before: [UInt32], _ after: [UInt32]) -> Double? {
        guard !before.isEmpty, before.count == after.count else { return nil }
        var sum: UInt64 = 0
        for i in before.indices {
            for shift in [0, 8, 16] {
                let a = Int((before[i] >> shift) & 255), b = Int((after[i] >> shift) & 255)
                sum += UInt64(abs(a - b))
            }
        }
        return Double(sum) / (Double(before.count) * 3 * 255)
    }
}

enum DoorwayQA {
    enum Failure: Error {
        case missingRoom, missingLight, resources, render, route, comparison
        case camera(StreetCameraStatus)
    }
    private struct Frame {
        let scene: SceneSnapshot
        let pixels: [UInt32]
    }
    private struct Peak {
        let score: Double
        let step: Int
        let before: [UInt32]
        let after: [UInt32]
    }

    static func run(layout: StreetLayout, decoration: SceneMesh, pointLight: ScenePointLight?,
                    cameraOccluders: CameraOccluders, cameraContinuity: StreetCameraContinuityOptions,
                    export: SmokeFrameExport?) throws {
        guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else { throw Failure.missingRoom }
        guard let pointLight else { throw Failure.missingLight }
        let renderer = try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout, decoration: decoration,
                                          pointLight: pointLight, cameraOccluders: cameraOccluders,
                                          cameraContinuity: cameraContinuity)
        let width = 256, height = 144
        let colorDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
                                                                  width: width, height: height, mipmapped: false)
        colorDesc.usage = .renderTarget
        colorDesc.storageMode = .shared
        let depthDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: StreetRenderer.depthFormat,
                                                                  width: width, height: height, mipmapped: false)
        depthDesc.usage = .renderTarget
        depthDesc.storageMode = .private
        guard let color = renderer.device.makeTexture(descriptor: colorDesc),
              let depth = renderer.device.makeTexture(descriptor: depthDesc) else { throw Failure.resources }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = StreetRenderer.sky
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1

        var blockedVisible = 0, blockedHidden = 0
        func render(_ scene: SceneSnapshot) throws -> Frame {
            guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.render }
            guard renderer.encode(scene: scene, aspect: Float(width) / Float(height), pass: pass, command: command,
                                  elapsed: Float(StreetSimulation.fixedStep))
            else { throw Failure.camera(renderer.cameraStatus) }
            let status = renderer.cameraStatus
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else { throw Failure.render }
            switch status {
            case .tracking, .driving: break
            case .blocked(let visible):
                if visible { blockedVisible += 1 } else { blockedHidden += 1 }
            default: throw Failure.camera(status)
            }
            var pixels = [UInt32](repeating: 0, count: width * height)
            pixels.withUnsafeMutableBytes {
                color.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                               from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            guard let first = pixels.first, pixels.contains(where: { $0 != first }) else { throw Failure.render }
            return Frame(scene: scene, pixels: pixels)
        }

        var simulation = StreetSimulation(layout: layout)
        var previous = try render(simulation.snapshot)
        var entryPeak: Peak?, exitPeak: Peak?
        var entryCount = 0, exitCount = 0, resets = 0, vehicleTransitions = 0
        func observe(_ scene: SceneSnapshot, phase: String, step: Int, reset: Bool = false) throws {
            let event = DoorwayFrameComparison.event(previousDriving: previous.scene.driving,
                                                     driving: scene.driving, reset: reset)
            if event != .continuous { renderer.resetCamera() }
            let current = try render(scene)
            switch event {
            case .reset: resets += 1
            case .vehicleTransition: vehicleTransitions += 1
            case .continuous:
                if (phase == "entry" || phase == "exit") && !current.scene.driving {
                    guard let score = DoorwayFrameComparison.difference(previous.pixels, current.pixels) else {
                        throw Failure.comparison
                    }
                    let peak = Peak(score: score, step: step, before: previous.pixels, after: current.pixels)
                    if phase == "entry" {
                        entryCount += 1
                        if entryPeak == nil || score > entryPeak!.score { entryPeak = peak }
                    } else {
                        exitCount += 1
                        if exitPeak == nil || score > exitPeak!.score { exitPeak = peak }
                    }
                }
            }
            previous = current
        }
        func advance(_ count: Int, controls: Controls, phase: String) throws {
            for step in 1...count {
                simulation.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
                try observe(simulation.snapshot, phase: phase, step: step)
            }
        }
        try advance(45, controls: Controls(steer: 1), phase: "turn")
        try advance(235, controls: Controls(throttle: 1), phase: "entry")
        guard room.bounds.contains(simulation.snapshot.player.position, margin: -0.4) else { throw Failure.route }
        try advance(235, controls: Controls(throttle: -1), phase: "exit")
        guard !room.bounds.contains(simulation.snapshot.player.position) else { throw Failure.route }
        try advance(45, controls: Controls(steer: -1), phase: "turn")
        try advance(45, controls: Controls(throttle: 1), phase: "approach")
        try advance(1, controls: Controls(interact: true), phase: "vehicle")
        guard simulation.snapshot.driving else { throw Failure.route }
        simulation = StreetSimulation(layout: layout)
        try observe(simulation.snapshot, phase: "reset", step: 1, reset: true)
        guard let entryPeak, let exitPeak, entryCount == 235, exitCount == 235,
              vehicleTransitions == 1, resets == 1 else { throw Failure.route }

        func report(_ phase: String, _ peak: Peak, _ comparisons: Int) throws {
            let flagged = peak.score > DoorwayFrameComparison.warningThreshold
            print(String(format: "%@: max adjacent RGB difference %.6f at step %d/%d — %@ (threshold %.2f)",
                         phase, peak.score, peak.step, comparisons, flagged ? "INVESTIGATE" : "not flagged",
                         DoorwayFrameComparison.warningThreshold))
            if let export {
                try export.write(peak.before, width: width, height: height, name: "\(phase)-before.png")
                try export.write(peak.after, width: width, height: height, name: "\(phase)-after.png")
            }
        }
        print("Doorway QA | \(renderer.device.name) | \(width)×\(height), one frame per 1/60 s simulation step")
        try report("entry", entryPeak, entryCount)
        try report("exit", exitPeak, exitCount)
        print("Excluded deliberate cuts: \(vehicleTransitions) vehicle transition, \(resets) reset.")
        print("Camera blocked: \(blockedVisible) frames with proxy samples visible; \(blockedHidden) with samples hidden.")
        if let export { print("Worst frame pairs saved to \(export.directory.path).") }
        print("Diagnostic only: image changes can have other causes; inspect frames and playtest in motion.")
    }
}
