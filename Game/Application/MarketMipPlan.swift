import AegisMetal
import Foundation
import Metal

/// Share one detail tier across the regional mineral and masonry maps.
/// This is the logical mip payload only. One tier down is the minimum
/// authored quality, including when the device gives no recommendation.
struct MarketMipPlan {
  static let mineralEdge = 1024
  let residency: MaterialMipResidency

  init?(mode: String?, recommendedBytes: UInt64) {
    if mode == "baseline" { return nil }
    let compactBytes = 114 << 20
    let budget: Int
    switch mode {
    case "full": budget = 454 << 20
    case "compact": budget = compactBytes
    default: budget = max(compactBytes, Int(recommendedBytes / 64))
    }
    var maps = CityMaterials.recipes.map { MaterialMipResidency.Map(edge: $0.1, format: .r8) }
    maps.append(.init(edge: Self.mineralEdge, format: .rgba8))
    guard let plan = MaterialMipResidency(maps: maps, maximumBytes: budget, maximumDrop: 1) else {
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
