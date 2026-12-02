import MonsoonWorld
import simd

enum BungalowHygieneVisuals {
  static func shows(_ layer: BungalowAppearance.Layer, selectedVisible: Bool, lowerLayersHidden: Bool) -> Bool {
    selectedVisible && !(lowerLayersHidden && (layer == .innerBottom || layer == .outerBottom))
  }

  static func isWet(_ layer: BungalowAppearance.Layer, itemID: String, wetItemIDs: Set<String>) -> Bool {
    (layer == .innerBottom || layer == .outerBottom) && wetItemIDs.contains(itemID)
  }

  static func puddleHeight(at position: SIMD2<Float>) -> Float {
    // The bungalow's interior floor and backyard terrace are flush overlays.
    if (42.635...45.975).contains(position.x) && (4.90...7.66).contains(position.y) { return 0.082 }
    if (44.50...48.30).contains(position.x) && (-7.0 ... -2.8).contains(position.y) { return 0.09 }
    if KavyaBungalow.house.contains(position) { return 0.069 }
    if position.y >= 7.8 && position.y <= 18.6 && position.x >= 39.5 && position.x <= 60.5 { return 0.076 }
    if (-17.86 ... -16.33).contains(position.y) { return 0.072 }
    if position.y <= -17.86 { return 0.066 }
    if position.y < -8 && position.y > -17.8 && abs(position.x - 50) <= 1.1 { return 0.09 }
    return 0.04
  }

  static func puddleMesh() -> QuarterStreetscape {
    var kit = QuarterStreetscape()
    let color: V3 = [0.22,0.205,0.13]
    let positions: [V3] = [[-0.48,0,-0.38],[0.48,0,-0.38],[0.48,0,0.38],[-0.48,0,0.38]]
    let uv: [SIMD2<Float>] = [[-1,-1],[1,-1],[1,1],[-1,1]]
    let indices = [0,1,2,0,2,3]
    kit.batches[.bungalowDamp] = indices.map { QuarterVertex(positions[$0],[0,1,0],uv[$0],color) }
    return kit
  }
}
