import AegisCore
import AegisMetal
import Metal

enum BootstrapSmoke {
    enum Failure: Error { case resources, encoding, emptyFrame }

    static func draw(layout: StreetLayout) throws {
        let renderer = try StreetRenderer(color: .bgra8Unorm_srgb, layout: layout)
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
              let depth = renderer.device.makeTexture(descriptor: depthDescriptor),
              let command = renderer.queue.makeCommandBuffer() else { throw Failure.resources }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = StreetRenderer.sky
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        guard renderer.encode(scene: StreetSimulation(layout: layout).snapshot,
                              aspect: Float(width) / Float(height), pass: pass, command: command)
        else { throw Failure.encoding }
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
        print("Monsoon Republic: game-owned district loaded; AEGIS produced a nonuniform Metal frame on \(renderer.device.name).")
    }
}
