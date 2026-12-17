import AegisCore
import Metal
import MonsoonWorld
import simd

/// One texel per 4 m square. Every roof is stored in map coordinates, so the
/// indirect illumination of a street stays put as the resident window moves.
/// White and other one-pixel fallbacks are ignored by the surface shader.
struct RegionalRoofField {
  static let width = 1500, height = 1000
  static let pitch: Float = 4
  static let maxStamps = 1024
  private(set) var pixels = [SIMD4<UInt8>](repeating: .zero, count: width*height)
  private(set) var stamps = 0

  // Elevation in metres above -8, with zero reserved for open sky. Ignore
  // unrepresentable or oversized objects rather than saturating their extent.
  @discardableResult
  mutating func stamp(_ bounds: Bounds, top: Float, color: V3) -> Bool {
    let lo = (bounds.lower-RegionalAtlas.bounds.lower)/Self.pitch
    let hi = (bounds.upper-RegionalAtlas.bounds.lower)/Self.pitch
    guard stamps < Self.maxStamps, top.isFinite, (-7...247).contains(top),
          (0..<3).allSatisfy({ (0...1).contains(color[$0]) }),
          lo.x >= 0, lo.y >= 0, hi.x <= Float(Self.width), hi.y <= Float(Self.height),
          lo.x < hi.x, lo.y < hi.y, (hi-lo).max() <= 48 else { return false }
    let code = UInt8((top+8).rounded())
    let sample = SIMD4<UInt8>(UInt8(color.x*255),UInt8(color.y*255),UInt8(color.z*255),code)
    // Sample texel centres only. A broad-phase map cannot resolve railings.
    for z in Int(ceil(lo.y-0.5))..<Int(ceil(hi.y-0.5)) {
      for x in Int(ceil(lo.x-0.5))..<Int(ceil(hi.x-0.5)) {
        let i = z*Self.width+x
        if code > pixels[i].w { pixels[i] = sample }
      }
    }
    stamps += 1
    return true
  }

  static func region() -> Self {
    var map = Self()
    for building in DenseCoast.buildings {
      map.stamp(building.lot.bounds,top:building.roof,color:[0.57,0.49,0.38])
    }
    for lot in RegionalAtlas.infillBlocks {
      map.stamp(lot.bounds,top:lot.roof,color:QuarterStreetscape.renderTint(lot))
    }
    for (index,site) in RegionalAtlas.sites.enumerated() {
      switch site.kind {
      case .crane, .gate, .rampart: continue
      default: break
      }
      let tint: V3 = site.kind == .tower ? [0.19,0.28,0.33] : [0.55,0.39,0.25]
      let floor = RegionalHomes.home(forSite:index)?.floorY
        ?? RegionalShops.shop(forSite:index)?.floorY ?? RegionalAtlas.ground(site.center)
      map.stamp(site.bounds,top:floor+site.height,color:tint)
    }
    return map
  }

  func texture(_ device: any MTLDevice) -> (any MTLTexture)? {
    let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,
      width:Self.width, height:Self.height, mipmapped:false)
    desc.usage = .shaderRead
    desc.storageMode = .shared
    guard device.hasUnifiedMemory, let tex = device.makeTexture(descriptor:desc) else { return nil }
    tex.label = "Regional roof reflectance and elevation"
    pixels.withUnsafeBytes {
      tex.replace(region:MTLRegionMake2D(0,0,Self.width,Self.height),mipmapLevel:0,
                  withBytes:$0.baseAddress!,bytesPerRow:Self.width*4)
    }
    return tex
  }
}
