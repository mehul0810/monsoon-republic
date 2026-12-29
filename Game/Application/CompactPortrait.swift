import AegisAssets
import AegisCore
import simd

/// Load-time correction for the six compact portrait meshes that share the
/// original facial reduction. Brow and eye fitting also supports the second
/// standard donor. Keep the separate high-resolution study intact.
enum CompactPortrait {
  // The skin either side of the opening shares the head and neck. Follow its
  // measured blend before applying independent eye rotations, even on a turn.
  static func socket(neck: simd_float4x4, head: simd_float4x4) -> simd_float4x4 {
    neck * Float(0.43) + head * Float(0.57)
  }

  /// Bound only the anterior ridge below the lids. The envelope interpolates
  /// between intact cheek and temple contours, in the donor's bind-space metres.
  private static func excess(_ p: V3) -> Float {
    func fade(_ lo: Float, _ hi: Float, _ x: Float) -> Float {
      let t = min(1,max(0,(x-lo)/(hi-lo)))
      return t*t*(3-2*t)
    }
    let x = abs(p.x)
    let across = fade(0.013,0.030,x) * (1-fade(0.074,0.085,x))
    let along = fade(1.472,1.510,p.y) * (1-fade(1.550,1.561,p.y))
    let orbital = fade(1.505,1.544,p.y) * (1-fade(0.041,0.065,x))
    let r = x/0.075, rr = r*r
    let bound = 0.146 - rr*(0.026+0.034*rr) - 0.0125*orbital
    let over = p.z-bound
    // Smooth the transition to the intact face. Leave positive thickness
    // along z, including at the peak of the ridge.
    let ramp = over <= 0 ? 0 : (over < 0.003 ? over*over/0.006 : over-0.0015)
    let first = 0.93 * across * along * min(0.046,ramp)
    // Two much smaller ridges survive on this reduction. Taper only the
    // measured lower cheek and the outside of the nose. Neither the lip
    // boundary, central tip nor the eye margins move with this correction.
    guard p.y > 1.488, p.y < 1.534, p.z > 0.085 else { return first }
    let cheek = fade(1.488,1.500,p.y) * (1-fade(1.521,1.534,p.y))
      * fade(0.018,0.032,-p.x) * (1-fade(0.051,0.068,-p.x))
    let wing = fade(1.493,1.499,p.y) * (1-fade(1.514,1.520,p.y))
      * fade(0,0.008,p.x) * (1-fade(0.020,0.029,p.x))
    let c = SIMD2((p.x+0.041)/0.020,(p.y-1.510)/0.0105)
    let w = SIMD2((p.x-0.014)/0.0092,(p.y-1.504)/0.0084)
    let relief = 0.00335*cheek*exp(-simd_length_squared(c))+0.0064*wing*exp(-simd_length_squared(w))
    return first+fade(0.085,0.110,p.z)*relief
  }


  /// The reduced brow ribbons are rigid to the skull, but the skin under
  /// them blends two joints. Sample that skin once in bind space. Keep the
  /// artist's arcs and use the unused second UV for feathering the edges.
  struct Brow {
    let head: Float
    let vertex: SceneMesh.Vertex
  }

  static func brows(_ bindings: [SkinBinding], highSockets: Bool = false) -> [V3:Brow] {
    guard bindings.count <= 8 else { return [:] }
    let bounds: ClosedRange<Float> = highSockets ? 1.668...1.695 : 1.558...1.584
    // The higher sockets have several brow vertices behind the skin.
    let clearance: ClosedRange<Float> = highSockets ? -0.0045...0.0025 : 0.001...0.006
    var hair = [SceneMesh.Vertex]()
    for b in bindings {
      for s in b.mesh.submeshes where s.material.rawValue == 8 {
        guard hair.isEmpty, s.indexRange.count == 72 else { return [:] }
        for index in Set(b.mesh.indices[s.indexRange]) {
          let v = b.mesh.vertices[Int(index)]
          guard bounds.contains(v.position.y), v.position.z > 0.12,
                (0...1).contains(v.uv.x), v.uv.y == 0 else { return [:] }
          hair.append(v)
        }
      }
    }
    guard hair.count == 28 else { return [:] }
    var samples = [V3:(z:Float,head:Float)]()
    var triangles = 0
    for b in bindings {
      for s in b.mesh.submeshes where s.material.rawValue == 1 {
        triangles += s.indexRange.count/3
        guard triangles <= 6500 else { return [:] }
        for start in stride(from:s.indexRange.lowerBound,to:s.indexRange.upperBound,by:3) {
          let a = Int(b.mesh.indices[start])
          let c = Int(b.mesh.indices[start+1])
          let d = Int(b.mesh.indices[start+2])
          let p = b.mesh.vertices[a].position
          let q = b.mesh.vertices[c].position
          let r = b.mesh.vertices[d].position
          let lo = simd_min(p,simd_min(q,r)), hi = simd_max(p,simd_max(q,r))
          guard hi.z > 0.110, hi.y >= bounds.lowerBound, lo.y <= bounds.upperBound else { continue }
          let u = q-p, v = r-p
          let det = u.x*v.y - u.y*v.x
          guard abs(det) > 1e-12 else { continue }
          func head(_ index: Int) -> Float {
            let m = b.influences[index]
            var weight: Float = 0
            for j in 0..<4 where m.jointIndices[j] == 5 { weight += m.weights[j] }
            return weight
          }
          for brow in hair {
            let h = brow.position
            guard h.x >= lo.x, h.x <= hi.x, h.y >= lo.y, h.y <= hi.y else { continue }
            let l = h-p
            let x = (l.x*v.y - l.y*v.x)/det
            let y = (u.x*l.y - u.y*l.x)/det
            guard x >= 0, y >= 0, x+y <= 1 else { continue }
            let z = p.z + x*u.z + y*v.z
            if z > (samples[h]?.z ?? 0) {
              samples[h] = (z,(1-x-y)*head(a) + x*head(c) + y*head(d))
            }
          }
        }
      }
    }
    var result = [V3:Brow]()
    for vertex in hair {
      let p = vertex.position
      guard let hit = samples[p], clearance.contains(p.z-hit.z),
            (0.48...0.75).contains(hit.head) else { return [:] }
      let pair = hair.filter { $0.uv.x == vertex.uv.x && $0.position.x*p.x > 0 }
      guard pair.count == 2 else { return [:] }
      let upper: Float = pair.contains { $0.position.y > p.y } ? 0 : 1
      var v = p
      v.z = hit.z + 0.00155
      result[p] = Brow(head:hit.head,vertex:.init(position:v,normal:vertex.normal,uv:[vertex.uv.x,upper]))
    }
    return result
  }

  private static func ramp(_ lo: Float, _ hi: Float, _ x: Float) -> Float {
    let t = min(1,max(0,(x-lo)/(hi-lo)))
    return t*t*(3-2*t)
  }

  // The second reduction stretched the nasal tip by 15 mm compared
  // with the original Idris portrait (201.7 vs 186.7 mm in bind space).
  // Keep its bridge, each donor's asymmetry, and all lip and lid vertices.
  static func nasalDepth(_ p: V3) -> V3 {
    guard p.y > 1.620, p.y < 1.665, p.z > 0.163, abs(p.x) < 0.040 else { return p }
    let across = 1-ramp(0.026,0.040,abs(p.x))
    let along = ramp(1.620,1.631,p.y)*(1-ramp(1.650,1.665,p.y))
    return p - V3(0,0,min(0.01595,0.39*(p.z-0.163)*across*along))
  }

  // Measure a closed-mouth response once, in the standard head's rest
  // space. Subtract the neutral contact solve so a smile cannot apply
  // the lip seal or eyelid fit a second time. Gaze and blink remain live.
  static let greeting: PortraitExpression? = {
    guard let clip = FacialPerformance(expressions:[.init(tick:0,smile:0.39)],
                                       visemes:[],maximumKeys:1),
          let key = clip.sample(at:0) else { return nil }
    return PortraitExpression(sample:key)
  }()

  static func response(_ v: SceneMesh.Vertex, anatomy: PortraitAnatomy) -> V3 {
    let p = v.position
    let mid = (anatomy.negativeEye+anatomy.positiveEye)*0.5
    let below = mid.y-p.y
    let delta = p-anatomy.mouth
    guard below > 0.016, abs(delta.y) < 0.052, abs(delta.x) < 0.067,
          delta.z > -0.072, let greeting else { return .zero }
    let probe = SceneMesh.Vertex(position:p,normal:v.normal,uv:v.uv)
    guard let a = anatomy.deform(probe,region:.face,pose:.neutral),
          let b = anatomy.deform(probe,region:.face,pose:greeting) else { return .zero }
    let mask = ramp(0.016,0.030,below)*(1-ramp(0.030,0.052,abs(delta.y)))
      * (1-ramp(0.048,0.067,abs(delta.x))) * ramp(-0.072,-0.040,delta.z)
    return (b.position-a.position)*mask
  }

  // Under the jaw both standard reductions switch abruptly from a
  // 24% chest weight to a neck/skull-only blend. A nod doubles the
  // resulting ridge back over itself. Ease off that chest contribution
  // above the shared collar, preserving the original neck/skull ratio.
  static func jaw(_ p: V3, _ source: SkinBinding.Influences, highSockets high: Bool)
    -> SkinBinding.Influences {
    let height = p.y - (high ? 1.542 : 1.437)
    guard height > -0.052, p.z > 0.050, abs(p.x) < 0.062 else { return source }
    let joints = source.jointIndices
    var weights = source.weights
    guard let chest = (0..<4).first(where:{ joints[$0] == 3 }),
          weights[chest] > 0, weights[chest] < 0.5,
          (0..<4).allSatisfy({ weights[$0] == 0 || (3...5).contains(joints[$0]) }) else { return source }
    let lift = ramp(0.050,0.099,p.z) * ramp(-0.052,-0.006,height)
      * (1-ramp(0.037,0.062,abs(p.x)))
    weights[chest] *= 1-lift
    let sum = (weights.x+weights.y)+(weights.z+weights.w)
    return SkinBinding.Influences(jointIndices:joints,weights:weights/sum) ?? source
  }

  struct Profile {
    let position, normal: V3
    func apply(to v: SceneMesh.Vertex) -> SceneMesh.Vertex {
      .init(position:position,normal:normal,uv:v.uv,tangent:v.tangent)
    }
  }

  // Shallow midline groove between the cupid's bow and nasal base.
  // Restrict the displacement to the front skin of each fitted reduction.
  static func philtrumDepth(_ p: V3, high: Bool) -> Float {
    let x = p.x - (high ? 0.005 : 0.001)
    let height = p.y - (high ? 1.6026-0.051*x : 1.4896+0.111*x)
    let vertical = ramp(0.009,0.013,height)*(1-ramp(0.015,0.020,height))
    return 0.00055*vertical*(1-ramp(0,0.0055,abs(x)))*ramp(0.112,0.135,p.z)
  }

  /// Fit normals to the actual reduced triangles. Differentiating a
  /// continuous contour at individual vertices misses long triangles
  /// spanning a ridge. Average local corners only on the corrected skin.
  static func profiles(_ parts: [SkinBinding], highSockets high: Bool) -> [V3:Profile] {
    guard parts.count == 5 else { return [:] }
    var normals = [V3:V3](), samples = [V3:SceneMesh.Vertex]()
    var adjacent = [V3:Set<V3>]()
    var triangles = 0
    let low: Float = high ? 1.611 : 1.477, top: Float = high ? 1.673 : 1.557
    for part in parts {
      let mesh = part.mesh
      for s in mesh.submeshes where s.material.rawValue == 1 {
        triangles += s.indexRange.count/3
        guard triangles <= 5200 else { return [:] }
        for i in stride(from:s.indexRange.lowerBound,to:s.indexRange.upperBound,by:3) {
          let a = mesh.vertices[Int(mesh.indices[i])]
          let b = mesh.vertices[Int(mesh.indices[i+1])]
          let c = mesh.vertices[Int(mesh.indices[i+2])]
          let lo = simd_min(a.position,simd_min(b.position,c.position))
          let hi = simd_max(a.position,simd_max(b.position,c.position))
          guard hi.y > low, lo.y < top, hi.z > 0.085, hi.x > -0.080, lo.x < 0.080 else { continue }
          let keys = [a.position,b.position,c.position]
          let v = [a,b,c].map { source -> V3 in
            if let point = samples[source.position] { return point.position }
            let fitted = high ? SceneMesh.Vertex(position:nasalDepth(source.position),normal:source.normal,uv:source.uv)
                              : contour(source)
            let depth = philtrumDepth(source.position,high:high)
            let vertex = SceneMesh.Vertex(position:fitted.position-V3(0,0,depth),normal:fitted.normal,uv:fitted.uv)
            samples[source.position] = vertex
            return vertex.position
          }
          let face = simd_cross(v[1]-v[0],v[2]-v[0])
          guard simd_length_squared(face) > 1e-14 else { continue }
          let n = simd_normalize(face)
          for j in 0..<3 {
            let k = (j+1)%3, l = (j+2)%3
            let angle = atan2(simd_length(face),simd_dot(v[k]-v[j],v[l]-v[j]))
            normals[keys[j],default:.zero] += n*angle
            adjacent[keys[j],default:[]].insert(keys[k])
            adjacent[keys[j],default:[]].insert(keys[l])
          }
        }
      }
    }
    guard (4600...5200).contains(triangles) else { return [:] }
    var out = [V3:Profile]()
    for (p,v) in samples {
      let x = abs(p.x), z = v.position.z
      let blend: Float
      if high {
        blend = ramp(1.614,1.620,p.y)*(1-ramp(1.665,1.673,p.y))
          * (1-ramp(0.040,0.048,x))*ramp(0.137,0.163,z)
      } else {
        let cheek = ramp(0.014,0.025,x)*(1-ramp(0.057,0.078,x))
        let nose = 1-ramp(0.015,0.023,x)
        let coverage = max(cheek,nose*0.86)
        blend = ramp(1.485,1.505,p.y)*(1-ramp(1.536,1.549,p.y))*ramp(0.087,0.121,z)*coverage
      }
      guard blend > 0 || v.position != p else { continue }
      let weight = max(blend,philtrumDepth(p,high:high)/0.00055)
      var n = v.normal
      if weight > 0, let sum = normals[p], simd_length_squared(sum)>1e-10 {
        let center = simd_normalize(sum)
        // The nasal wings lost the most support loops in the reduction.
        // Ease just this ridge into its cheeks. Protect the nostril opening,
        // central tip, philtrum and the edges of the eyelids.
        let wingX = ramp(0.006,0.012,x)*(1-ramp(0.019,0.029,x))
        let wingY = p.y-(high ? 1.631 : 1.516)
        let wing = wingX*(1-ramp(0.005,0.013,abs(wingY)))
        var smoothed = center*(3-2.15*wing)
        // Deterministic across processes, including vertices split for UVs.
        let ring = (adjacent[p] ?? []).sorted { ($0.x,$0.y,$0.z) < ($1.x,$1.y,$1.z) }
        for q in ring {
          guard let next = normals[q], simd_length_squared(next)>1e-10 else { continue }
          let direction = simd_normalize(next)
          smoothed += direction*ramp(0.24-0.16*wing,0.82-0.24*wing,simd_dot(direction,center))
        }
        let fitted = simd_normalize(smoothed)
        let candidate = (1-weight)*n + weight*fitted
        if simd_length_squared(candidate)>1e-10 { n = simd_normalize(candidate) }
      }
      out[p] = Profile(position:v.position,normal:n)
    }
    return out
  }

  static func contour(_ vertex: SceneMesh.Vertex) -> SceneMesh.Vertex {
    let p = vertex.position
    guard p.z > 0.065, (1.472...1.561).contains(p.y), abs(p.x) <= 0.085 else { return vertex }
    let offset = excess(p)
    guard offset > 0, p.z-offset < p.z else { return vertex }
    // Inverse transpose of the depth change. Preserve the original split
    // normals and UVs at seams instead of averaging across them.
    let h: Float = 0.0001
    func derivative(_ d: V3) -> Float { (excess(p+d) - excess(p-d))/(2*h) }
    let n = vertex.normal
    let scale = 1-derivative([0,0,h])
    let normal = V3(n.x*scale+n.z*derivative([h,0,0]),n.y*scale+n.z*derivative([0,h,0]),n.z)
    return .init(position:p-V3(0,0,offset),normal:simd_normalize(normal),uv:vertex.uv)
  }
}
