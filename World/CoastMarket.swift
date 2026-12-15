import Foundation
import AegisCore
import simd

extension RegionalAtlas {
  /// Eight closed shopfronts and companion planters along the south promenade.
  public enum CoastMarket {
    public static let enabled = enhanced && ProcessInfo.processInfo.environment["MR_COAST_MARKET"] == "1"
    public static let detailed = enabled && ProcessInfo.processInfo.environment["MR_MARKET_DETAIL"] == "1"
    public static let bays = (0..<8).map { 1145 + Float($0)*11 }
    public static let front: Float = 279
    public static let planter: Float = 287
    // Append these after indexed interiors. The follow camera and the vehicle
    // rectangle sweep then use the same closed footprints as walking.
    public static let obstacles: [Bounds] = enabled ? bays.flatMap { x in
      [Bounds([x-4.95,front-8],[x+4.95,front]),
       Bounds([x-2.1,planter-0.86],[x+2.1,planter+0.86])]
    } : []

    public static func blocked(_ point: Point, radius: Float) -> Bool {
      guard enabled, abs(point.y-280) <= 10+radius else { return false }
      return obstacles.contains { $0.contains(point,margin:radius) }
    }
  }
}
