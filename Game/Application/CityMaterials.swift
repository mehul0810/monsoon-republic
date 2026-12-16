import AegisMetal
import Metal

/// Shared linear height/pigment masks. Each facade uses a metric repeat with a full mip pyramid.
enum CityMaterials {
  static let recipes: [(QuarterStreetscape.Finish, Int)] = [(.limeRender,4096),(.castConcrete,8192),(.firedBrick,16384)]

  static func bake(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary,
                   requiredFinishes: Set<QuarterStreetscape.Finish>? = nil,
                   market: MarketMipPlan? = nil) throws
    -> [QuarterStreetscape.Finish: MTLTexture] {
    guard let function = library.makeFunction(name: "cityMasonry") else { throw QuarterDrawError.allocation }
    let pipeline = try device.makeComputePipelineState(function: function)
    var maps = [QuarterStreetscape.Finish: MTLTexture]()
    for (index, recipe) in recipes.enumerated() {
      let (finish, sourceEdge) = recipe
      let edge = market?.residency.residentEdge(at: index) ?? sourceEdge
      if let requiredFinishes, !requiredFinishes.contains(finish) { continue }
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: edge, height: edge, mipmapped: true)
      descriptor.storageMode = .private
      descriptor.usage = [.shaderRead,.shaderWrite]
      guard let map = device.makeTexture(descriptor: descriptor), let cmd = queue.makeCommandBuffer(),
            let enc = cmd.makeComputeCommandEncoder() else { throw QuarterDrawError.allocation }
      map.label = "\(finish) \(edge) linear relief"
      enc.setComputePipelineState(pipeline)
      enc.setTexture(map, index: 0)
      var kind = UInt32(finish.rawValue)
      enc.setBytes(&kind, length: MemoryLayout<UInt32>.size, index: 0)
      enc.dispatchThreads(MTLSize(width: edge, height: edge, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
      enc.endEncoding()
      guard let mips = cmd.makeBlitCommandEncoder() else { throw QuarterDrawError.allocation }
      mips.generateMipmaps(for: map)
      mips.endEncoding()
      cmd.commit()
      cmd.waitUntilCompleted()
      guard cmd.status == .completed else { throw cmd.error ?? QuarterDrawError.allocation }
      maps[finish] = map
    }
    return maps
  }
}
