import Foundation
import Metal
import MonsoonAssets

/// One optional set for the entire promenade, independent of sector ownership.
/// Construct it once at load time. Never bind a half-loaded colour/relief pair.
struct RegionalArcadeSurfaces {
  let paving, pavingRelief, plaster, plasterRelief: any MTLTexture

  // Two 1024² sRGB pigments and two 512² linear relief maps including all mips.
  static let bytes = 2 * ((1024*1024*4-1)/3 + (512*512*4-1)/3) * 4
  static func fits(_ recommended: UInt64) -> Bool {
    UInt64(bytes) <= recommended / 256
  }

  init(device: any MTLDevice, queue: any MTLCommandQueue,
       read: (String, Int) throws -> Data = DistrictDecoration.quarterRaster) throws {
    func map(_ name: String, pigment: Bool) throws -> any MTLTexture {
      let edge = pigment ? 1024 : 512
      let key = "arcade-" + name + (pigment ? "-pigment" : "-relief")
      let data = try read(key, edge)
      let texture = try quarterTexture(edge, edge, data, pigment, device: device, queue: queue)
      texture.label = key
      return texture
    }
    paving = try map("basalt", pigment: true)
    pavingRelief = try map("basalt", pigment: false)
    plaster = try map("limewash", pigment: true)
    plasterRelief = try map("limewash", pigment: false)
  }
}
