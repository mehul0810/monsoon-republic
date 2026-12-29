import AegisCore
import MonsoonWorld
import simd

/// One profile for both the streamed tree and its distant silhouette.
/// RegionalAtlas still owns all trunks, clearances and collision.
struct RegionalCanopy {
  enum Form: CaseIterable { case mangrove, orchard, fig, sal, cedar }
  let form: Form
  private let coastal: Bool
  let root: SIMD2<Float>
  let height, spread, bearing: Float
  let pigment: V3
  let scatter: ProgressiveScatter2D

  init(_ tree: RegionalAtlas.Grove) {
    root = tree.center
    coastal = tree.eastern && !tree.palm
    let samples = ProgressiveScatter2D(seed: UInt64(tree.seed))
    scatter = samples
    // A stand shares its growing conditions. A short second scale breaks
    // the regular cell spacing without moving a trunk away from its collider.
    let stand = (sin(root.x * 0.028 + root.y * 0.019) + cos(root.y * 0.043 - root.x * 0.016)) * 0.25 + 0.5
    let age = samples.point(at: 0)
    let grain = samples.point(at: 1)
    let vigour = stand * 0.56 + age.x * 0.44
    let scale: Float = 0.53 + vigour * 0.94
    let lush = simd_smoothstep(0.18,0.73,stand + (age.y-0.5)*0.34)
    let green: V3
    if tree.mangrove {
      form = .mangrove
      height = 5.6 * scale
      spread = (6.4 + 3.4*lush) * scale
      green = [0.075,0.177,0.039]
    } else if tree.eastern || root.y > 260 || (root.x < -1250 && root.y > -450) {
      form = .fig
      height = 12.5 * scale
      spread = (8.8 + 2.3*lush) * scale
      green = [0.070,0.151,0.034]
    } else if root.x >= 0 {
      form = .cedar
      height = 16 * scale
      spread = (4.1 + 1.7*lush) * (0.74 + age.y * 0.48)
      green = [0.041,0.102,0.059]
    } else if root.x < -1250 {
      form = .sal
      height = 16.8 * scale
      spread = (8.7 + 3.6*lush) * scale
      green = [0.060,0.143,0.039]
    } else {
      form = .orchard
      height = 9.4 * scale
      spread = (6.3 + 2.4*lush) * (0.72 + vigour * 0.56)
      green = [0.092,0.180,0.039]
    }
    bearing = grain.y * (2 * .pi)
    // Drier sites lean toward olive; shaded wet sites stay green. Both
    // meshes inherit this pigment, so a streamed crown never jumps hue.
    let blush = V3(0.043,0.021,-0.006) * (grain.x * grain.x)
    pigment = (green + blush) * (0.70 + 0.39 * stand + 0.22 * age.y)
  }

  private func ray(_ angle: Float) -> V3 { [cos(angle),0,sin(angle)] }

  /// Height on the 40 m backdrop fan, including its 10 m sector-edge
  /// subdivisions. A 10 m streamed height can float over a distant valley.
  static func backdropHeight(_ p: SIMD2<Float>) -> Float {
    let cell = (p - RegionalAtlas.bounds.lower) / 40
    let offset = SIMD2(floor(cell.x),floor(cell.y)) * 40
    let centre = RegionalAtlas.bounds.lower + offset + [20,20]
    let delta = p - centre
    let normal = abs(delta.x) > abs(delta.y) ? 0 : 1
    let tangent = 1 - normal
    let weight = abs(delta[normal]) / 20
    let middle = RegionalAtlas.ground(centre)
    guard weight > 0 else { return middle }
    var a = centre
    a[normal] += delta[normal] < 0 ? -20 : 20
    let step: Float = Int(a[normal]).isMultiple(of: 200) ? 10 : 40
    let along = (delta[tangent] / weight + 20) / step
    let segment = min(40 / step - 1, max(0, floor(along)))
    a[tangent] += segment * step - 20
    var b = a
    b[tangent] += step
    let start = RegionalAtlas.ground(a)
    let edge = start + (RegionalAtlas.ground(b) - start) * (along - segment)
    return middle + (edge - middle) * weight
  }

  /// Two crossed, sloping shoulders plus one rooted fork.
  /// The UV remains constant across all five triangles for sector masking.
  func appendDistant(to vertices: inout [QuarterVertex]) {
    let p = V3(root.x, Self.backdropHeight(root), root.y)
    let up = V3(0,1,0)
    let uv = root + [4000,0]
    func vertex(_ v: V3, _ n: V3, _ gain: Float, _ coverage: Float) -> QuarterVertex {
      var result = QuarterVertex(p + v, simd_normalize(n), uv, pigment * gain)
      result.tint.w = coverage
      return result
    }
    let tall = form == .cedar
    let broad = form == .mangrove || form == .fig
    let axis = ray(bearing)
    let cross = ray(bearing + .pi/2)
    let arm = axis * (spread * 0.31)
    let fork = up * (height * 0.74) + cross * (spread * 0.12)
    vertices += [
      vertex(-up * 0.41, up, 0.25, 0.70),
      vertex(fork - arm, up - axis, 0.48, 0.88),
      vertex(fork + arm, up + axis, 0.57, 0.88)
    ]
    for i in 0..<2 {
      let sample = scatter.point(at: UInt32(i + 2))
      let dir = ray(bearing + Float(i) * 1.52)
      let across = simd_cross(up,dir)
      let reach = spread * (0.91 + 0.26 * sample.y)
      let shoulder: Float = broad ? 0.57 : (form == .sal ? 0.24 : 0.38)
      let cap = tall ? reach * 0.08 : reach * (shoulder + 0.23 * sample.x)
      let lift = i == 0 ? height : height * ((broad ? 0.78 : 0.64) + 0.18 * sample.x)
      let offset = dir * ((sample.y - 0.5) * reach * 0.61) + across * (reach * 0.47)
      let left = vertex(offset - dir * cap + up * lift, up - dir * 0.4, 1.22, 1)
      let rightHeight = lift * (0.78 + 0.19 * sample.y)
      let right = vertex(offset + dir * cap + up * rightHeight, up + dir * 0.47, 1.05, 1)
      let skirt: Float = form == .mangrove ? 0.19 : (form == .fig ? 0.41 : 0.29)
      let bottom = height * (tall ? 0.18 : skirt + sample.x * 0.13)
      // Give the rim real depth. A vertical card has a zero projected
      // area in the overhead view and unstable winding at distant roots.
      let rim = V3(-dir.z,0,dir.x) * (reach * 0.38)
      let a = vertex(up * bottom - dir * reach + rim, -dir, 0.45, 0)
      let b = vertex(up * (bottom + height * 0.13) + dir * reach + rim, dir, 0.63, 0)
      vertices += [left,a,right,right,a,b]
    }
  }

  /// Small cutout boughs rooted in the same crown as its depth-casting heart.
  /// Each orientation lives in world space. Walking around a fig reveals
  /// several layers, including a lower fan when looking up from the trunk.
  private func coastalBoughs(center: V3, angle: Float, width: Float, span: Float, depth: Float,
                             color: V3, key: UInt32, to kit: inout QuarterStreetscape) {
    let up = V3(0,1,0)
    for i in 0..<12 {
      let sample = scatter.point(at:key+UInt32(i+1))
      let azimuth = angle + Float(i)*2.39996 + (sample.y-0.5)*0.9
      let out = ray(azimuth), tangent = simd_cross(up,out)
      let radius: Float = i<3 ? 0.19 : 0.46+sample.x*0.22
      let layer: Float = i<3 ? 0.56-Float(i)*0.45 : (i%2==0 ? 0.26 : -0.31)
      let location = center + out*(span*radius) + up*(depth*(layer+(sample.y-0.5)*0.54))
      let side = tangent*(width*(0.45+0.23*sample.y))
      let lift = depth*(0.54+0.35*sample.x)
      let drape: Float = i%3==1 ? -0.74 : (sample.y-0.4)*0.74
      let crown = up*lift + out*(drape*span*0.58)
      let tint = color * V3(3.35,2.32,4.06) * (0.94+0.43*sample.x)
      let vertical = 0.58+layer*0.32
      func vertex(_ horizontal: Float, _ top: Bool) -> QuarterVertex {
        let p = location + side*horizontal + (top ? crown : -crown)
        let n = simd_normalize(out*0.82 + tangent*(horizontal*0.63) + up*(top ? 0.91 : -0.35))
        let light: Float = top ? vertical+0.48 : vertical-0.16
        let uv = SIMD2<Float>((horizontal+1)*0.5, top ? 0 : 1)
        return QuarterVertex(p,n,uv,tint*light)
      }
      let a = vertex(-1,false), b = vertex(1,false), c = vertex(1,true), d = vertex(-1,true)
      kit.batches[.coastalBough,default:[]] += [a,b,c,a,c,d]
    }
  }

  func appendNear(to kit: inout QuarterStreetscape) {
    let p = V3(root.x,RegionalAtlas.meshGround(root),root.y)
    let up = V3(0,1,0)
    let lean = ray(bearing) * (0.09 + 0.26 * scatter.point(at: 0).y)
    let fork = p + lean + up * (height * (0.19 + 0.13 * scatter.point(at: 3).y))
    let bark = V3(0.142,0.094,0.061) * (0.72 + scatter.point(at: 2).x * 0.54)

    // A tapered branch has an orthogonal section even when growing
    // sideways. Bury trunk bases and each tidal prop in the local bed.
    func branch(_ a: V3, _ b: V3, _ radius: Float, _ end: Float, sides: Int) {
      let direction = simd_normalize(b - a)
      let axis = abs(direction.y) > 0.94 ? V3(1,0,0) : up
      let x = simd_normalize(simd_cross(direction,axis))
      let z = simd_cross(x,direction)
      func ring(_ i: Int) -> V3 {
        let angle = Float(i % sides) * (2 * .pi / Float(sides))
        return x * cos(angle) + z * sin(angle)
      }
      let length = simd_distance(a,b)
      func skin(_ i: Int, _ tip: Bool) -> QuarterVertex {
        let radial = ring(i)
        let point = tip ? b+radial*end : a+radial*radius
        // Smooth the tapered ring but keep the original silhouette, face
        // count and collision. One UV turn wraps exactly at the last seam.
        let normal = simd_normalize(radial + direction*((radius-end)/length))
        let uv = SIMD2(Float(i)/Float(sides),tip ? length : 0)
        var v = QuarterVertex(point,normal,uv,bark)
        v.tint.w = 2
        return v
      }
      for i in 0..<sides {
        if coastal && !RegionalAtlas.rebuilt {
          let lo = skin(i,false), hi = skin(i,true)
          let loNext = skin(i+1,false), hiNext = skin(i+1,true)
          kit.batches[.wood,default:[]] += [lo,hi,hiNext,lo,hiNext,loNext]
        } else {
          let normal = ring(i), next = ring(i+1)
          let tint = bark * (0.86 + 0.11 * Float(i % 3))
          kit.quad(a + normal * radius, b + normal * end, b + next * end,
                   a + next * radius, .wood, tint)
        }
      }
    }

    let cedar = form == .cedar
    let top = cedar ? p + lean + up * (height * 0.94) : fork
    let flare = cedar ? Float(0.34)
      : (form == .mangrove ? 0.43 + spread * 0.018 : min(0.41,0.32+0.02*spread))
    branch(p - up * 0.62, top, flare, cedar ? 0.05 : 0.28, sides: 8)
    if form == .mangrove {
      for i in 0..<4 {
        let delta = ray(bearing + Float(i) * (.pi/2)) * 1.36
        let q = root + SIMD2(delta.x,delta.z)
        branch([q.x,RegionalAtlas.meshGround(q)-0.27,q.y],fork,0.116,0.085,sides:6)
      }
    }

    // Four staggered whorls of drooping boughs. Each four-triangle spray
    // fits the same 192 foliage vertices as the low-budget mountain trees.
    if cedar {
      for i in 0..<16 {
        let t = Float(i) / 15
        let sample = scatter.point(at: UInt32(i + 2))
        let at = p + (top-p) * (0.31 + 0.69 * t)
        let dir = ray(bearing + Float(i) * 2.39996)
        let reach = spread * (1.16 - 0.88*t) * (0.79 + sample.x * 0.37)
        let side = simd_cross(up,dir) * (reach * 0.82)
        // Keep low limbs above head height, even on short, wide trees.
        let drop = min(reach * (0.61 + sample.y * 0.34), max(0,at.y-p.y-2.1))
        let tip = at + dir * reach - up * drop
        // Needle sprays are darker close to the trunk and catch lighter
        // green at the growing tip. Each folded vane has its own normal.
        let shade = pigment * (0.71 + 0.45 * t + 0.12 * sample.x)
        let across = simd_cross(up,dir)
        func leaf(_ v: V3, _ u: Float, _ weight: Float) -> QuarterVertex {
          let n = simd_normalize(up+dir*(0.44+0.56*weight)+across*((u-0.5)*0.89))
          let sun = 0.82+0.29*weight+0.10*sample.y
          let tint = shade*sun+V3(0.016,0.021,0.003)*(weight*t)
          return QuarterVertex(v,n,[u,weight],tint)
        }
        let root = leaf(at,0.5,0)
        let end = leaf(tip,0.5,1)
        let spine = leaf((at+tip)*0.5 + up*(0.21*reach),0.5,0.44)
        let split = sample.x * 0.32
        let l = leaf(at+(tip-at)*(0.28+split) - side*(1-split),0,0.83)
        let r = leaf(at+(tip-at)*(0.66-split) + side*(0.59+split),1,0.83)
        kit.batches[.districtLeaf,default:[]] += [root,l,spine, spine,l,end, root,spine,r, spine,end,r]
      }
      return
    }

    // Keep a margin for the longest overhanging bough above the carriageway.
    // The eastern windbreak owns the same trunk and stem layout at every LOD.
    let clearance = coastal ? max(0,RegionalAtlas.carriageway(root).distance-8.7) : .infinity
    let radius = min(spread,clearance/1.82)
    // Each leader has a closed inner crown and a fringe of leaf sprays.
    let flat = form == .fig || form == .mangrove
    for i in 0..<6 {
      let seed = scatter.point(at: UInt32(i+2))
      let angle = bearing + Float(i) * 2.39996 + 0.61 * seed.y
      let reach = radius * (i == 5 ? 0.18 : 0.29 + seed.x * 0.34)
      let aspect = scatter.point(at: 6).x
      let rise = i == 5 ? 0.83 : (flat ? 0.45 : 0.39) + 0.24 * seed.y + 0.10 * aspect
      let tip = p + ray(angle) * reach + up * (height * rise)
      branch(fork,tip,0.19,0.068,sides:6)
      for j in 0...1 {
        let key = UInt32(10 + (i*2 + j) * 13)
        let shape = scatter.point(at: key)
        let dir = ray(angle + (shape.y - 0.5) * 1.9)
        let side = simd_cross(up,dir)
        let span = radius * (j == 0 ? 0.45 + 0.19 * shape.x : 0.28 + 0.17 * shape.y)
        let width = span * (0.64 + 0.38 * seed.x)
        let aspect: Float = flat ? 0.70 : (form == .sal ? 1.06 : 0.94)
        let depth = height * aspect * (j == 0 ? 0.17 + 0.07 * shape.y : 0.12 + 0.05 * shape.x)
        let spill = dir * (span * (0.4 + 0.26*seed.y)) - up * (depth * (0.14 + shape.x * 0.3))
        let center = j == 0 ? tip : tip + spill
        let color = pigment * (0.79 + 0.41 * shape.x + 0.16 * seed.y)
                    + V3(0.012,0.022,0.001)*(shape.y*shape.y)
        if coastal {
          coastalBoughs(center:center,angle:angle,width:width,span:span,depth:depth,
                        color:color,key:key,to:&kit)
        }
        func leaf(_ offset: V3, _ normal: V3, _ gain: Float, _ weight: Float) -> QuarterVertex {
          let n = simd_normalize(normal)
          let uv = SIMD2<Float>(0.5 + 0.39 * simd_dot(side,n),weight)
          // The upward shoulder is a lighter, younger layer. It and the
          // shadowed heart are sampled consistently in the shader.
          let growth = max(0,n.y)*weight
          let tint = (color+V3(0.014,0.025,0.003)*growth)*gain
          return QuarterVertex(center+offset*(coastal ? 0.46 : 1),n,uv,tint)
        }
        let cap = leaf(up * depth + side * (width * (shape.y-0.5) * 0.59),up,1.24,0.29)
        let base = leaf(-up * depth - dir * (span * 0.19),-up,0.37,0.22)
        if j == 1 {
          // The eight-face heart shades both sides of a spray. Leave gaps
          // between its six hanging fans so the sky breaks through the rim.
          func shoulder(_ k: Int) -> QuarterVertex {
            let a = Float(k%4) * (.pi/2)
            let rim = (dir*(span*cos(a)) + side*(width*sin(a))) * 0.52
            return leaf(rim,dir*cos(a) + side*sin(a),0.79,0.57)
          }
          var a = shoulder(0)
          for k in 1...4 {
            let b = shoulder(k)
            kit.batches[.districtLeaf,default:[]] += [cap,a,b, a,base,b]
            a = b
          }
          for k in 0..<6 {
            let noise = scatter.point(at:key+1+UInt32(k))
            let axis = ray(angle + Float(k)*(.pi/3) + (noise.y-0.5)*0.43)
            let cross = simd_cross(up,axis)
            let extent = span * (0.87+noise.x*0.44)
            let half = width * (0.21+0.15*noise.y)
            let drop = depth * ((flat ? 0.26 : 0.47)+0.43*noise.y)
            let hub = leaf(up*(depth*0.30),up,0.76,0.18)
            let tip = leaf(axis*extent-up*drop,axis+up*0.27,0.68,1)
            let rib = axis*(extent*0.61) + up*(depth*(0.4-noise.x*0.54))
            let l = leaf(rib-cross*half,up-cross*0.72,0.83+noise.y*0.29,0.62)
            let r = leaf(rib+cross*half,up+cross*0.72,0.71+noise.x*0.36,0.76)
            kit.batches[.districtLeaf,default:[]] += [hub,l,tip, hub,tip,r]
          }
          continue
        }
        func rim(_ k: Int, upper: Bool) -> QuarterVertex {
          let index = k % 5
          let noise = scatter.point(at: key + UInt32(index + (upper ? 1 : 6)))
          let a = Float(index) * 1.256637 + (upper ? 0 : 0.628319) + (noise.x-0.5)*0.4
          let outward = dir * cos(a) + side * sin(a)
          let radius = (upper ? Float(0.65) : 0.79) + noise.y * 0.43
          let planar = dir * (cos(a)*span) + side * (sin(a)*width)
          let lift = upper ? 0.45 + 0.34 * noise.x : -0.16 - 0.6 * noise.x
          let gain = (upper ? Float(0.84) : 0.42) + noise.y * 0.25
          return leaf(planar * radius + up * (depth * lift), outward + up * lift, gain,0.62 + 0.38 * noise.y)
        }
        var a = rim(0,upper:true), b = rim(0,upper:false)
        for k in 1...5 {
          let c = rim(k,upper:true), d = rim(k,upper:false)
          kit.batches[.districtLeaf,default:[]] += [
            cap,a,c, a,b,c, c,b,d, b,base,d
          ]
          a = c
          b = d
        }
      }
    }
  }
}
