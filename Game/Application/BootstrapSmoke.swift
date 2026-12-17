import AegisCore
import MonsoonAssets
import MonsoonWorld
import AegisMetal
import Metal

enum BootstrapSmoke {
    enum Failure: Error {
        case resources, encoding, emptyFrame, doorway, absentDecoration, absentTexture, absentLighting, distantStreetChanged
        case camera(StreetCameraStatus)
    }

    struct Prepared: Sendable {
        let flat: SceneMesh
        let scenes: [SceneSnapshot]
    }

    static func makeQueue() throws -> EngineJobSystem {
        guard let config = EngineJobSystemConfiguration(maximumConcurrentJobs: 1, maximumQueuedJobs: 2,
                                                        maximumOutstandingMemoryBytes: 64 << 20)
        else { throw Failure.resources }
        return EngineJobSystem(configuration: config)
    }

    static func decode(on jobs: EngineJobSystem) throws -> EngineJobHandle<SceneMesh> {
        try jobs.submit { try DistrictDecoration.routeDecoration(textured: false) }
    }

    static func prepare(layout: StreetLayout) async throws -> Prepared {
        let jobs = try makeQueue()
        do {
            let asset = try decode(on: jobs)
            let route = try jobs.submit {
                var simulation = StreetSimulation(layout: layout)
                var scenes = [simulation.snapshot]
                for tick in 0..<285 {
                    try Task.checkCancellation()
                    let controls = tick < 45 ? Controls(steer: 1) : Controls(throttle: 1)
                    simulation.advance(elapsed: StreetSimulation.fixedStep, controls: controls)
                    scenes.append(simulation.snapshot)
                }
                return scenes
            }
            let prepared = try await Prepared(flat: asset.value(), scenes: route.value())
            _ = await jobs.shutdown()
            return prepared
        } catch {
            _ = await jobs.shutdown()
            throw error
        }
    }

    static func draw(prepared: Prepared, layout: StreetLayout, decoration: SceneMesh, pointLight: ScenePointLight?,
                     cameraOccluders: CameraOccluders, cameraContinuity: StreetCameraContinuityOptions,
                     export: SmokeFrameExport? = nil) throws {
        guard let pointLight else { throw Failure.absentLighting }
        let renderer = try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout, decoration: decoration,
                                          pointLight: pointLight, cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity)
        let unlit = try StreetRenderer(device: renderer.device, color: .bgra8Unorm_srgb,
                                       layout: layout, decoration: decoration, cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity)
        let control = try StreetRenderer(device: renderer.device, color: .bgra8Unorm_srgb, layout: layout, pointLight: pointLight, cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity)
        let flat = try StreetRenderer(device: renderer.device, color: .bgra8Unorm_srgb, layout: layout,
                                      decoration: prepared.flat, pointLight: pointLight,
                                      cameraOccluders: cameraOccluders, cameraContinuity: cameraContinuity)
        let width = 256, height = 144
        let colorDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false
        )
        colorDescriptor.usage = .renderTarget
        colorDescriptor.storageMode = .shared
        let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: StreetRenderer.depthFormat, width: width, height: height, mipmapped: false
        )
        depthDescriptor.usage = .renderTarget
        depthDescriptor.storageMode = .private
        guard let color = renderer.device.makeTexture(descriptor: colorDescriptor),
              let depth = renderer.device.makeTexture(descriptor: depthDescriptor) else { throw Failure.resources }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = StreetRenderer.sky
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        func frame(_ snapshot: SceneSnapshot, with renderer: StreetRenderer) throws -> [UInt32] {
            guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.encoding }
            guard renderer.encode(scene: snapshot, aspect: Float(width) / Float(height),
                                  pass: pass, command: command, elapsed: Float(StreetSimulation.fixedStep))
            else { throw Failure.camera(renderer.cameraStatus) }
            let status = renderer.cameraStatus
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else {
                throw RenderError.badCommand(command.error?.localizedDescription ?? "Incomplete smoke frame")
            }
            guard status == .tracking else { throw Failure.camera(status) }
            var pixels = [UInt32](repeating: 0, count: width * height)
            pixels.withUnsafeMutableBytes {
                color.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                               from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            guard let first = pixels.first, pixels.contains(where: { $0 != first }) else { throw Failure.emptyFrame }
            return pixels
        }

        guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else { throw Failure.doorway }
        guard prepared.scenes.count == 286 else { throw Failure.doorway }
        func frames(_ scene: SceneSnapshot) throws -> [[UInt32]] {
            try [frame(scene, with: renderer), frame(scene, with: unlit),
                 frame(scene, with: control), frame(scene, with: flat)]
        }
        var views = try frames(prepared.scenes[0])
        let street = views[0]
        guard street == views[1] else { throw Failure.distantStreetChanged }
        for scene in prepared.scenes[1...45] {
            views = try frames(scene)
        }
        let outside = views[0]
        guard zip(outside, views[2]).lazy.filter({ $0 != $1 }).prefix(12).count == 12 else {
            throw Failure.absentDecoration
        }
        guard zip(outside, views[3]).lazy.filter({ $0 != $1 }).prefix(12).count == 12 else {
            throw Failure.absentTexture
        }
        for scene in prepared.scenes[46...285] {
            views = try frames(scene)
        }
        guard room.bounds.contains(prepared.scenes[285].player.position, margin: -0.4) else { throw Failure.doorway }
        let inside = views[0]
        let insideUnlit = views[1]
        var warmPixelCount = 0
        var maxRedIncrease = 0
        var changedInteriorPixels = 0
        for (lit, control) in zip(inside, insideUnlit) {
            let red = Int((lit >> 16) & 255) - Int((control >> 16) & 255)
            let blue = Int(lit & 255) - Int(control & 255)
            maxRedIncrease = max(maxRedIncrease, red)
            if lit != control { changedInteriorPixels += 1 }
            if red >= 8 && red - blue >= 4 { warmPixelCount += 1 }
            if warmPixelCount == 100 { break }
        }
        guard warmPixelCount == 100 else {
            print("Lighting comparison failed: \(changedInteriorPixels) changed pixels, \(warmPixelCount) warm pixels, red max \(maxRedIncrease).")
            throw Failure.absentLighting
        }
        guard zip(outside, inside).lazy.filter({ $0 != $1 }).prefix(100).count == 100 else {
            throw Failure.emptyFrame
        }
        if let export {
            try export.write(street, width: width, height: height, name: "street.png")
            try export.write(outside, width: width, height: height, name: "doorway.png")
            try export.write(inside, width: width, height: height, name: "room.png")
            print("Smoke frames saved to \(export.directory.path).")
        }
        print("Monsoon Republic: AEGIS rendered distinct frames with empty, tint-only and textured controls and verified warm light stays in the room on \(renderer.device.name).")
    }
}
