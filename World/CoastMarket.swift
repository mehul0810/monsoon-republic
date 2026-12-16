import Foundation
import AegisCore
import simd

extension RegionalAtlas {
  /// Eight shopfronts and companion planters along the south promenade.
  public enum CoastMarket {
    public static let enabled = enhanced && (RegionalAtlas.landscape || ProcessInfo.processInfo.environment["MR_COAST_MARKET"] == "1")
    public static let detailed = enabled && (RegionalAtlas.landscape || ProcessInfo.processInfo.environment["MR_MARKET_DETAIL"] == "1")
    public static let showcase = detailed && (RegionalAtlas.landscape || ProcessInfo.processInfo.environment["MR_MARKET_SHOWCASE"] == "1")
    public static let silkStudy = showcase && (RegionalAtlas.landscape || ProcessInfo.processInfo.environment["MR_SILK_STUDY"] == "1")
    public static let surfaceStudy = silkStudy && (RegionalAtlas.landscape || ProcessInfo.processInfo.environment["MR_SURFACE_STUDY"] == "1")
    public static let bays = (0..<8).map { 1145 + Float($0)*11 }
    public static let front: Float = 279
    public static let planter: Float = 287
    // Append these after indexed interiors. The follow camera and the vehicle
    // rectangle sweep then use the same closed footprints as walking.
    public static let openShops: [Float] = showcase ? [bays[2],bays[3]] : []
    public static let floorLevels = openShops.map { RegionalAtlas.surface([$0,front]) }
    public static func floor(at p: Point) -> Float? {
      guard showcase, (front-8...front).contains(p.y) else { return nil }
      for (i,x) in openShops.enumerated() where abs(p.x-x) <= 4.95 { return floorLevels[i] }
      return nil
    }
    public static let obstacles: [Bounds] = enabled ? bays.flatMap { x -> [Bounds] in
      let seat = Bounds([x-2.1,planter-0.86],[x+2.1,planter+0.86])
      guard openShops.contains(x) else {
        return [Bounds([x-4.95,front-8],[x+4.95,front]),seat]
      }
      return [seat,
              Bounds([x-4.95,front-8],[x+4.95,front-5.6]),
              Bounds([x-4.95,front-5.6],[x-3.5,front]),
              Bounds([x+3.5,front-5.6],[x+4.95,front]),
              Bounds([x-3.5,front-0.35],[x-1.45,front+0.105]),
              Bounds([x+1.45,front-0.35],[x+3.5,front+0.105])]
    } : []

    public static func blocked(_ point: Point, radius: Float) -> Bool {
      guard enabled, abs(point.y-280) <= 10+radius else { return false }
      return obstacles.contains { $0.contains(point,margin:radius) }
    }
  }
}
