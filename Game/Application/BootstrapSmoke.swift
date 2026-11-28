import AegisCore
import MonsoonAssets
import MonsoonWorld
import AegisMetal
import Metal

enum BootstrapSmoke {
    enum Failure: Error { case resources, encoding, emptyFrame, doorway, absentDecoration, absentTexture }

    static func draw(layout: StreetLayout, decoration: SceneMesh) throws {
        let renderer = try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout, decoration: decoration)
        let control = try StreetRenderer(device: renderer.device, color: .bgra8Unorm_srgb, layout: layout)
        let flat = try StreetRenderer(device: renderer.device, color: .bgra8Unorm_srgb, layout: layout,
                                      decoration: DistrictDecoration.roomAwning(textured: false))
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
            guard let command = renderer.queue.makeCommandBuffer(),
                  renderer.encode(scene: snapshot, aspect: Float(width) / Float(height),
                                  pass: pass, command: command) else { throw Failure.encoding }
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else {
                throw RenderError.badCommand(command.error?.localizedDescription ?? "Incomplete smoke frame")
            }
            var pixels = [UInt32](repeating: 0, count: width * height)
            pixels.withUnsafeMutableBytes {
                color.getBytes($0.baseAddress!, bytesPerRow: width * 4,
                               from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            }
            guard let first = pixels.first, pixels.contains(where: { $0 != first }) else { throw Failure.emptyFrame }
            return pixels
        }

        guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex] else { throw Failure.doorway }
        var simulation = StreetSimulation(layout: layout)
        for _ in 0..<45 { simulation.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(steer: 1)) }
        let outside = try frame(simulation.snapshot, with: renderer)
        let outsideWithoutMesh = try frame(simulation.snapshot, with: control)
        guard zip(outside, outsideWithoutMesh).lazy.filter({ $0 != $1 }).prefix(12).count == 12 else {
            throw Failure.absentDecoration
        }
        let outsideFlat = try frame(simulation.snapshot, with: flat)
        guard zip(outside, outsideFlat).lazy.filter({ $0 != $1 }).prefix(12).count == 12 else {
            throw Failure.absentTexture
        }
        for _ in 0..<240 { simulation.advance(elapsed: StreetSimulation.fixedStep, controls: Controls(throttle: 1)) }
        guard room.bounds.contains(simulation.snapshot.player.position, margin: -0.4) else { throw Failure.doorway }
        let inside = try frame(simulation.snapshot, with: renderer)
        guard zip(outside, inside).lazy.filter({ $0 != $1 }).prefix(100).count == 100 else {
            throw Failure.emptyFrame
        }
        print("Monsoon Republic: AEGIS rendered distinct frames with empty, tint-only and textured controls and both sides of the doorway on \(renderer.device.name).")
    }
}
