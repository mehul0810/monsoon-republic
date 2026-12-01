import AegisCore
import MonsoonWorld
import simd

/// Cell faces share one shaded vertex at each world lattice point. A one-sample
/// border lets adjacent sectors calculate identical derivatives independently.
private struct RegionalTerrainGrid {
  private let width: Int
  private let vertices: [QuarterVertex]

  init(origin: SIMD2<Float>, columns: Int, rows: Int, step: Float, underlay: Float = 0) {
    width = columns + 1
    let pitch = columns + 3
    var heights: [Float] = []
    heights.reserveCapacity(pitch * (rows + 3))
    for z in -1...(rows + 1) {
      for x in -1...(columns + 1) {
        heights.append(RegionalAtlas.ground(origin + SIMD2(Float(x), Float(z)) * step))
      }
    }
    var result: [QuarterVertex] = []
    result.reserveCapacity((columns + 1) * (rows + 1))
    for z in 0...rows {
      for x in 0...columns {
        let i = (z + 1) * pitch + x + 1
        let n = HeightfieldNormal.sample(west: heights[i-1], east: heights[i+1],
          north: heights[i-pitch], south: heights[i+pitch], spacing: SIMD2(repeating: step)) ?? V3(0,1,0)
        let p = origin + SIMD2(Float(x), Float(z)) * step
        let height = heights[i]
        let material = Self.material(at: p, height: height, normal: n)
        result.append(QuarterVertex([p.x,height-underlay,p.y], n, material.coverage, material.color))
      }
    }
    vertices = result
  }

  subscript(_ x: Int, _ z: Int) -> QuarterVertex { vertices[z * width + x] }

  private static func material(at p: SIMD2<Float>, height: Float, normal: V3)
    -> (color: V3, coverage: SIMD2<Float>) {
    // Broad bands of exposed rock cross the slope at an oblique angle. Evaluate
    // the same geology at both resolutions and before lowering the distant mesh.
    let strata = sin(p.x/52 + p.y/91 + height/34 + 0.7*sin(p.y/74))
    let exposure = simd_smoothstep(0.08, 0.46, 1-normal.y)
    let highlands = simd_smoothstep(980, 1840, -p.y)
    let rock = highlands * min(1, 0.42 + 0.58*exposure + 0.14*strata)
    let snowLine = 685 + 39*sin(p.x/113) + 22*sin(p.y/77) + 85*exposure
    let snow = simd_smoothstep(snowLine-39, snowLine+33, height) * simd_smoothstep(0.40, 0.78, normal.y)
    func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b-a)*t }

    let west = 1-simd_smoothstep(-1480,-1220,p.x)
    var ground = mix([0.33,0.34,0.21], [0.16,0.25,0.12], west)
    // Keep the terraces' cultivated strips while easing their old ten-metre block edges.
    let fields = simd_smoothstep(700,820,-p.y) * (1-simd_smoothstep(1890,2020,-p.y))
      * (1-simd_smoothstep(1160,1320,p.x))
    let crop = 0.5 + 0.5*sin((height+2*sin(p.x/79))*0.436)
    ground = mix(ground, mix([0.175,0.25,0.095], [0.36,0.36,0.16], crop), fields)
    let stone = mix([0.20,0.19,0.16], [0.37,0.32,0.245], 0.5+0.5*strata)
    ground = mix(ground, stone, rock)
    if height < RegionalAtlas.waterLevel(p) + 35 {
      let sand = 1-simd_smoothstep(8,32,RegionalAtlas.bank(p))
      ground = mix(ground, [0.37,0.31,0.20], sand)
    }
    let exposedGround = highlands * (1 - 0.82 * fields * (1-exposure))
    return (mix(ground, [0.84,0.88,0.89], snow), [exposedGround, snow])
  }
}

private extension QuarterVertex {
  var worldPoint: V3 { V3(p.x,p.y,p.z) }
}

extension QuarterStreetscape {
  mutating func appendTerrain(_ sector: RegionalAtlas.Sector) {
    let step: Float = 10
    let count = Int(RegionalAtlas.sectorSize / step)
    let grid = RegionalTerrainGrid(origin: sector.lower, columns: count, rows: count, step: step)
    for z in 0..<count {
      for x in 0..<count {
        let center = sector.lower + SIMD2(Float(x)+0.5,Float(z)+0.5)*step
        if CityPlan.bounds.contains(center) { continue }
        let a = grid[x,z], b = grid[x,z+1], c = grid[x+1,z+1], d = grid[x+1,z]
        let apron = (2110..<2230).contains(center.x) && (370..<440).contains(center.y)
        if apron {
          appendHardGround(a.worldPoint,b.worldPoint,c.worldPoint, .quaySlab)
          appendHardGround(a.worldPoint,c.worldPoint,d.worldPoint, .quaySlab)
        } else if center.y == RegionalAtlas.berthLip.upper.y+step/2
                    && center.x > RegionalAtlas.berthLip.lower.x && center.x < RegionalAtlas.berthLip.upper.x {
          let bed = RegionalAtlas.waterLevel(center)-0.65
          let lowA = V3(a.p.x,bed,a.p.z), lowD = V3(d.p.x,bed,d.p.z)
          appendHardGround(lowA,b.worldPoint,c.worldPoint, .cement)
          appendHardGround(lowA,c.worldPoint,lowD, .cement)
        } else {
          batches[.regionalGround, default: []] += [a,b,c,a,c,d]
        }
        if RegionalAtlas.bank(center) < 8 {
          func water(_ v: QuarterVertex) -> V3 { [v.p.x,RegionalAtlas.waterLevel([v.p.x,v.p.z]),v.p.z] }
          let port = (1660...2450).contains(center.x) && center.y > 400
          quad(water(a),water(b),water(c),water(d),port ? .harbourWater : .window,
               port ? [0.044,0.129,0.122] : [0.075,0.29,0.29])
        }
      }
    }
  }

  private mutating func appendHardGround(_ a: V3, _ b: V3, _ c: V3, _ finish: Finish) {
    let normal = simd_normalize(simd_cross(b-a,c-a))
    let lamp = RegionalAtlas.transitShedCenter + SIMD2(Self.shedLampOffset.x,Self.shedLampOffset.z)
    let color: V3 = finish == .quaySlab ? [0.33,0.315,0.28] : [0.41,0.37,0.26]
    for p in [a,b,c] {
      let uv = finish == .quaySlab ? SIMD2(p.x-lamp.x,(p.z-lamp.y)/Self.shedBaySpacing) : SIMD2(p.x,p.z)/3
      batches[finish, default: []].append(QuarterVertex(p,normal,uv,color))
    }
  }

  /// Fixed underlay outside the active sector ring. It uses the same geology as the near grid.
  static func regionalHorizon() -> Self {
    var kit = Self()
    let columns = 120, rows = 42
    let grid = RegionalTerrainGrid(origin: [-3000,-3000], columns: columns, rows: rows, step: 50, underlay: 135)
    for z in 0..<rows {
      for x in 0..<columns {
        let a = grid[x,z], b = grid[x,z+1], c = grid[x+1,z+1], d = grid[x+1,z]
        if a.p.y+b.p.y+c.p.y+d.p.y > 0 {
          kit.batches[.distantLand, default: []] += [a,b,c,a,c,d]
        }
      }
    }
    return kit
  }
}
