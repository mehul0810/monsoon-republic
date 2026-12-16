import AegisCore
import simd

/// The coastal distributor is skyline scenery. Only the piers and terminal
/// buildings occupy the ground. There is no additional navigable road plane.
public enum RegionalFlyover {
  public typealias Point = SIMD2<Float>
  public static let halfWidth: Float = 5.6
  public static let supportInterval = 4

  // Equal eastings let us locate the closest span without a spatial index.
  // The reversal west of the market leaves room for both staggered towers.
  public static let spine: [Point] = {
    guard RegionalAtlas.landscape else { return [] }
    let rows: [Float] = [224,238,249,259,230,238,260,286,291,282,265]
    var points = [Point]()
    for i in 0..<(rows.count-1) {
      let a = rows[i], b = rows[i+1]
      let m = i == 0 ? 0 : (b-rows[i-1])*0.5
      let n = i+2 == rows.count ? 0 : (rows[i+2]-a)*0.5
      for j in 0..<8 {
        let t = Float(j)/8
        let z = a + t*(m + t*(3*(b-a)-2*m-n + t*(2*(a-b)+m+n)))
        points.append(Point(894+58*(Float(i)+t),z))
      }
    }
    points.append([1474,265])
    return points
  }()

  public static let obstacles: [Bounds] = {
    stride(from:0,to:spine.count,by:supportInterval).map { index in
      let p = spine[index]
      let half: Point = index == 0 || index == spine.count-1 ? [7,8] : [1.18,1.66]
      return Bounds(p-half,p+half)
    }
  }()

  public static func blocked(_ p: Point, radius: Float) -> Bool {
    guard p.x >= 887-radius, p.x <= 1481+radius, p.y >= 216-radius, p.y <= 300+radius else { return false }
    return obstacles.contains { $0.contains(p,margin:radius) }
  }

  /// Building and crown clearance only. Include the terminal corners as well
  /// as the swept deck, without making the entire ground corridor impassable.
  public static func overlapsDeck(_ p: Point, radius: Float) -> Bool {
    guard let first = spine.first, let last = spine.last, radius.isFinite, radius >= 0 else { return false }
    let margin = radius+halfWidth
    guard p.x >= first.x-7-margin, p.x <= last.x+7+margin,
          p.y >= 216-margin, p.y <= 300+margin else { return false }
    if blocked(p,radius:radius) { return true }
    for i in 1..<spine.count {
      let a = spine[i-1], b = spine[i]
      if p.x < a.x-margin { break }
      if p.x > b.x+margin { continue }
      let v = b-a
      let t = simd_clamp(simd_dot(p-a,v)/simd_length_squared(v),0,1)
      if simd_distance_squared(p,a+v*t) <= margin*margin { return true }
    }
    return false
  }
}

// Root collars only. The swaying crowns are well above the playable lanes.
extension RegionalAtlas {
  public static let promenadePalms: [Bounds] = {
    guard landscape else { return [] }
    // Leave the two turning aprons and the open-air service lane unobstructed.
    // Surveyed between the larger coastal groves, independent of their seed.
    let roots: [Point] = [[1085,315],[1094,323],[1120,319],[1133,314],[1154,322],[1172,315],
                          [1215,324],[1228,315],[1244,317],[1256,316],[1267,325],[1279,318]]
    return roots.map { Bounds($0-0.43,$0+0.43) }
  }()

  static func hitsPalm(_ p: Point, radius: Float) -> Bool {
    guard p.x >= 1084-radius, p.x <= 1280+radius, p.y >= 313-radius, p.y <= 326+radius else {
      return false
    }
    return promenadePalms.contains { $0.contains(p,margin:radius) }
  }
}
