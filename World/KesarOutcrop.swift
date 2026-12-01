import AegisCore
import simd

/// Original placement of two scanned boulders around the end of the Kesar road.
public enum KesarOutcrop {
  public enum Variant: Equatable, Sendable { case a, b }

  public struct Instance: Sendable {
    public let variant: Variant
    public let center: SIMD2<Float>
    public let baseY, scale, yaw: Float
    public let orientation: simd_quatf
    public let sector: RegionalAtlas.Sector
    /// Conservative, axis-aligned world-space bounds for camera clipping.
    public let cameraLower, cameraUpper: SIMD3<Float>

    private let reach: Float
    private let polygon: [SIMD2<Float>]

    fileprivate init(_ variant: Variant, center: SIMD2<Float>, scale: Float, yaw: Float) {
      self.variant = variant
      self.center = center
      self.scale = scale
      self.yaw = yaw
      let extent: SIMD2<Float> = variant == .a ? [0.64037, 0.91532] : [1.25826, 0.61215]
      let height: Float = variant == .a ? 0.99807 : 0.87452
      let dx = (RegionalAtlas.meshGround(center + [1, 0]) - RegionalAtlas.meshGround(center - [1, 0])) * 0.5
      let dz = (RegionalAtlas.meshGround(center + [0, 1]) - RegionalAtlas.meshGround(center - [0, 1])) * 0.5
      let up = simd_normalize(SIMD3<Float>(-dx, 1, -dz))
      let rotation = simd_normalize(simd_quatf(from: [0, 1, 0], to: up)
                                   * simd_quatf(angle: yaw, axis: [0, 1, 0]))
      orientation = rotation
      // Eight supporting planes enclose the scan's vertices up to 0.70 m
      // above its base, with 2 mm of source-space margin.
      let outline: [SIMD2<Float>] = variant == .a
        ? [[0.64237,-0.52709],[0.64237,0.71040],[0.43545,0.91732],[-0.07163,0.91732],
           [-0.64237,0.34658],[-0.64237,-0.36111],[-0.08616,-0.91732],[0.25214,-0.91732]]
        : [[1.26026,-0.35756],[1.26026,0.22449],[0.87061,0.61414],[-0.86789,0.61414],
           [-1.26026,0.22177],[-1.26026,-0.31805],[-0.96417,-0.61414],[1.00368,-0.61414]]
      let projected = outline.flatMap { p in
        [Float(0), 0.70].map { h -> SIMD2<Float> in
          let v = rotation.act(SIMD3(p.x, h, p.y) * scale)
          return [v.x, v.z]
        }
      }
      polygon = Self.convexHull(projected)
      reach = projected.map { simd_length($0) }.max()! + 0.005 * scale
      var lowest = Float.greatestFiniteMagnitude
      for a: Float in [-1, 0, 1] {
        for b: Float in [-1, 0, 1] {
          let offset = rotation.act(SIMD3(a * extent.x, 0, b * extent.y) * scale)
          lowest = min(lowest, RegionalAtlas.meshGround(center + [offset.x, offset.z]) - offset.y)
        }
      }
      let base = lowest - scale * 0.08
      baseY = base
      let cell = (center - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
      sector = RegionalAtlas.Sector(Int(floor(cell.x)), Int(floor(cell.y)))
      var lower = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
      var upper = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
      for x: Float in [-extent.x, extent.x] {
        for z: Float in [-extent.y, extent.y] {
          for y: Float in [0, height] {
            let corner = rotation.act(SIMD3(x, y, z) * scale) + SIMD3(center.x, base, center.y)
            lower = simd_min(lower, corner)
            upper = simd_max(upper, corner)
          }
        }
      }
      cameraLower = lower
      cameraUpper = upper
    }

    private static func convexHull(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
      let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
      func half(_ ordered: [SIMD2<Float>]) -> [SIMD2<Float>] {
        var hull: [SIMD2<Float>] = []
        for p in ordered {
          while hull.count >= 2 {
            let a = hull[hull.count - 2], b = hull[hull.count - 1]
            let u = b - a, v = p - b
            if u.x * v.y - u.y * v.x > 0 { break }
            hull.removeLast()
          }
          hull.append(p)
        }
        hull.removeLast()
        return hull
      }
      return half(sorted) + half(Array(sorted.reversed()))
    }

    /// Positive outside the footprint and negative inside.
    func signedDistance(_ point: SIMD2<Float>) -> Float {
      let p = point - center, points = polygon
      var nearest = Float.greatestFiniteMagnitude
      var inside = true
      for i in points.indices {
        let a = points[i], b = points[(i + 1) % points.count], edge = b - a
        let t = min(1, max(0, simd_dot(p - a, edge) / simd_length_squared(edge)))
        nearest = min(nearest, simd_length_squared(p - (a + edge * t)))
        if edge.x * (p.y - a.y) - edge.y * (p.x - a.x) < 0 { inside = false }
      }
      return sqrt(nearest) * (inside ? -1 : 1)
    }

    func blocksWalk(from: SIMD2<Float>, to: SIMD2<Float>, radius: Float) -> Bool {
      let limit = reach + radius
      guard simd_distance_squared(to, center) < limit * limit else { return false }
      let next = signedDistance(to)
      guard next < radius else { return false }
      let previous = signedDistance(from)
      return previous >= radius || next < previous - 0.00001
    }

    func blocksCar(center car: SIMD2<Float>, forward: SIMD2<Float>,
                                halfWidth: Float, halfLength: Float) -> Bool {
      let carRadius = sqrt(halfWidth * halfWidth + halfLength * halfLength)
      let limit = reach + carRadius
      guard simd_distance_squared(car, center) < limit * limit else { return false }
      let points = polygon
      let localCenter = car - center
      let f = forward
      let side = SIMD2(-f.y, f.x)
      func separated(_ axis: SIMD2<Float>) -> Bool {
        var minimum = Float.greatestFiniteMagnitude
        var maximum = -Float.greatestFiniteMagnitude
        for point in points {
          let projection = simd_dot(point, axis)
          minimum = min(minimum, projection)
          maximum = max(maximum, projection)
        }
        let middle = simd_dot(localCenter, axis)
        let radius = abs(simd_dot(f, axis)) * halfLength + abs(simd_dot(side, axis)) * halfWidth
        return middle + radius < minimum || middle - radius > maximum
      }
      if separated(f) || separated(side) { return false }
      for i in points.indices {
        let edge = points[(i + 1) % points.count] - points[i]
        if separated([-edge.y, edge.x]) { return false }
      }
      return true
    }
  }

  private static let terminal = SIMD2(RegionalAtlas.road.last!.x, RegionalAtlas.road.last!.z)
  private static let forward: SIMD2<Float> = {
    let previous = RegionalAtlas.road[RegionalAtlas.road.count - 2]
    return simd_normalize(terminal - SIMD2(previous.x, previous.z))
  }()
  private static let side = SIMD2(-forward.y, forward.x)

  /// Local coordinates are metres forward and sideways from the road terminus.
  public static let instances: [Instance] = {
    let placements: [(Variant, Float, Float, Float, Float)] = [
      (.a, 2, 8.4, 1.3, 0.3), (.b, 4.8, 9.3, 0.6, -0.5),
      (.b, 8, -9, 1.65, 0.8), (.a, 11, -9.8, 0.6, -0.6),
      (.b, 20, 13, 2.4, 0.6), (.a, 23.8, 15.4, 0.7, -1.0),
      (.a, 29, 12.5, 1.7, 1.4), (.b, 33, 15.7, 1.0, 0.1),
      (.b, 38, 20, 2.7, -0.7), (.a, 40.8, 23, 0.5, 0.9),
      (.a, 49, 24, 1.4, 1.2), (.b, 55, 20, 2.3, -0.3),
      (.a, 61, 27, 0.6, 0.4), (.b, 68, 31, 1.9, -1.0)
    ]
    return placements.map { variant, along, across, scale, yaw in
      Instance(variant, center: terminal + forward * along + side * across, scale: scale, yaw: yaw)
    }
  }()

  public static func blocksWalk(from: SIMD2<Float>, to: SIMD2<Float>, radius: Float) -> Bool {
    guard simd_distance_squared(to, terminal) < 120 * 120 else { return false }
    return instances.contains { $0.blocksWalk(from: from, to: to, radius: radius) }
  }

  public static func blocksCar(center: SIMD2<Float>, forward: SIMD2<Float>,
                               halfWidth: Float, halfLength: Float) -> Bool {
    guard simd_distance_squared(center, terminal) < 120 * 120 else { return false }
    return instances.contains {
      $0.blocksCar(center: center, forward: forward, halfWidth: halfWidth, halfLength: halfLength)
    }
  }
}
