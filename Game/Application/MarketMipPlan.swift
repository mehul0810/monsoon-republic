import AegisMetal
import Foundation
import Metal

/// Share one detail tier across the regional mineral and masonry maps.
/// This measures logical texel payload only. Keep the ordinary tier
/// unchanged. A second reduction is available for the overlapping Metal
/// study, whose additional frame targets displace the top masonry level.
struct MarketMipPlan {
  static let mineralEdge = 1024
  let residency: MaterialMipResidency

  init?(mode: String?, recommendedBytes: UInt64) {
    if mode == "baseline" { return nil }
    let compactBytes = 114 << 20
    // A 114 MiB chain set left too little room for retained HDR, motion
    // and depth targets in the overlapping scene. A complete 29 MiB set
    // leaves the target allocation independent of the device's model.
    let reduced = mode == "overlap"
    let budget: Int
    switch mode {
    case "full": budget = 454 << 20
    case "compact": budget = compactBytes
    default: budget = reduced ? 29 << 20 : max(compactBytes, Int(recommendedBytes / 64))
    }
    var maps = CityMaterials.recipes.map { MaterialMipResidency.Map(edge: $0.1, format: .r8) }
    maps.append(.init(edge: Self.mineralEdge, format: .rgba8))
    guard let plan = MaterialMipResidency(maps: maps, maximumBytes: budget, maximumDrop: reduced ? 2 : 1) else {
      return nil
    }
    residency = plan
  }

  func mineralTexture(device: any MTLDevice, rgba: Data) throws -> any MTLTexture {
    // RG slope, B pigment and A roughness all carry independent data.
    // Keep all four channels even on a device supporting BC1, BC4 and BC5.
    guard let texture = residency.uploadSlopeRoughness(at: CityMaterials.recipes.count,
             device: device, rgba: rgba, slopeScale: 0.72) else { throw QuarterDrawError.resource }
    texture.label = "Market mineral relief and roughness"
    return texture
  }
}
