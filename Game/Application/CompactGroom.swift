import AegisAssets
import AegisCore
import simd

/// The approved reduced grooms contain a continuous bed, separate short
/// two-triangle locks, and (on some actors) a long plait with its own UVs.
/// Fit only the short locks and their bed, once when loading the cast.
struct CompactGroom {
  struct Sample {
    let vertex: SceneMesh.Vertex
    let head, root: Float
  }
  let samples: [V3:Sample]
  let undercoat: [V3:Float]
  let hairline: HairlineGuide
  let roots: Int
  let lockCount: Int

  private struct Edge: Hashable {
    let a, b: V3
    init(_ x: V3, _ y: V3) {
      if first(x,y) { a = x; b = y } else { a = y; b = x }
    }
  }

  private static func first(_ a: V3, _ b: V3) -> Bool {
    a.x != b.x ? a.x < b.x : (a.y != b.y ? a.y < b.y : a.z < b.z)
  }

  private static func boundary(_ faces: [[V3]], bed: [V3:SceneMesh.Vertex]) -> (HairlineGuide,Int)? {
    var occurrences = [Edge:Int]()
    for face in faces {
      for i in 0..<3 { occurrences[Edge(face[i],face[(i+1)%3]),default:0] += 1 }
    }
    var links = [V3:[V3]]()
    for (e,n) in occurrences {
      guard n <= 2 else { return nil }
      if n == 1 {
        links[e.a,default:[]].append(e.b)
        links[e.b,default:[]].append(e.a)
      }
    }
    guard (3...95).contains(links.count), links.values.allSatisfy({ $0.count == 2 }),
          let start = links.keys.min(by:first) else { return nil }
    var loop = [start]
    while loop.count < links.count {
      guard let p = loop.last, let pair = links[p],
            let next = pair.filter({ !loop.contains($0) }).min(by:first) else { return nil }
      loop.append(next)
    }
    guard let last = loop.last, links[last]?.contains(start) == true else { return nil }
    var axes = [V3]()
    for i in loop.indices {
      let tangent = loop[(i+1)%loop.count]-loop[(i+loop.count-1)%loop.count]
      guard let normal = bed[loop[i]]?.normal else { return nil }
      let axis = simd_cross(tangent,normal)
      guard simd_length_squared(axis)>1e-12 else { return nil }
      axes.append(simd_normalize(axis))
    }
    let sign: Float = axes.reduce(Float.zero) { $0+$1.y } >= 0 ? 1 : -1
    var roots = [HairlineGuide.Root]()
    for i in loop.indices {
      let direction = axes[i]*2+axes[(i+1)%loop.count]+axes[(i+loop.count-1)%loop.count]
      guard simd_length_squared(direction) > 1e-6,
            let root = HairlineGuide.Root(position:loop[i],inward:simd_normalize(direction)*sign)
      else { return nil }
      roots.append(root)
    }
    roots.append(roots[0])
    guard let guide = HairlineGuide(roots:roots) else { return nil }
    return (guide,loop.count)
  }

  init?(_ bindings: [SkinBinding]) {
    guard bindings.count <= 8 else { return nil }
    var bed = [V3:SceneMesh.Vertex]()
    var strips = [Edge:[SceneMesh.Vertex]]()
    var faces = [[V3]](), skin = [(V3,Float)]()
    var inspected = 0
    for binding in bindings {
      let mesh = binding.mesh
      for sub in mesh.submeshes where sub.material.rawValue == 1 || sub.material.rawValue == 2 {
        inspected += sub.indexRange.count
        guard inspected <= 30_000 else { return nil }
        if sub.material.rawValue == 1 {
          var seen = Set<UInt16>()
          for index in mesh.indices[sub.indexRange] where seen.insert(index).inserted {
            let p = mesh.vertices[Int(index)].position
            guard p.y>1.49 else { continue }
            let w = binding.influences[Int(index)]
            let head = (0..<4).reduce(Float.zero) { $0+(w.jointIndices[$1]==5 ? w.weights[$1] : 0) }
            if head > 0.45 { skin.append((p,head)) }
          }
          continue
        }
        for i in stride(from:sub.indexRange.lowerBound,to:sub.indexRange.upperBound,by:3) {
          let t = (0..<3).map { mesh.vertices[Int(mesh.indices[i+$0])] }
          if t.allSatisfy({ $0.uv == .zero }) {
            for v in t { bed[v.position] = v }
            faces.append(t.map(\.position))
          } else if t.allSatisfy({ ($0.uv.x==0 || $0.uv.x==1) && (0...0.18).contains($0.uv.y) }) {
            // Vertices along a short lock share a single diagonal in UV
            // space. Pair only its two faces, including across pack splits.
            for i in 0..<3 {
              let a = t[i], b = t[(i+1)%3]
              if a.uv.x != b.uv.x && a.uv.y != b.uv.y {
                let edge = Edge(a.position,b.position)
                if strips[edge] == nil { strips[edge] = [a,b] }
                strips[edge]?.append(t[(i+2)%3])
              }
            }
          }
        }
      }
    }
    guard (400...550).contains(bed.count), (500...750).contains(strips.count),
          (800...1000).contains(faces.count), (64...5000).contains(skin.count),
          let (guide,count) = Self.boundary(faces,bed:bed) else { return nil }
    hairline = guide
    roots = count
    var result = [V3:Sample]()
    // Use the nearest skin's head/neck split so the edge follows the temple
    // as the wearer turns instead of lifting with the rigid skull joint.
    let positions = bed.keys.sorted(by:Self.first)
    // Match the scalp to the actual cap. Through small gaps in the reduced
    // cards the viewer should see roots rather than bare skin. Distances
    // outside the signed perimeter must never tint the face or ears.
    var coverage = [V3:Float]()
    for p in positions {
      guard let v = bed[p] else { return nil }
      let root = simd_smoothstep(-0.001,0.012,guide.distance(at:p) ?? 0.012)
      var closest = Float.infinity, head: Float = 1
      for (q,w) in skin {
        let d = simd_distance_squared(q,p)
        if d < closest { closest = d; head = w }
        if root > 0.2 && d < 0.017*0.017 {
          let density = root * (1-simd_smoothstep(Float(0.007*0.007),0.017*0.017,d))
          if density > coverage[q,default:0] { coverage[q] = density }
        }
      }
      result[p] = Sample(vertex:v,head:head,root:root)
    }
    // Keep the measured perimeter fixed. A small interior allowance keeps
    // skin from showing through the reduced cap when the neck rotates.
    // Assign each short card its anchor's translation so it stays planar.
    func allowance(_ anchor: Sample) -> V3 {
      let fade = simd_smoothstep(Float(0.2),1,anchor.root)
      let height = simd_smoothstep(Float(1.49),1.52,anchor.vertex.position.y)
      return anchor.vertex.normal * (0.0016 * fade * height)
    }
    let bedSamples = positions.compactMap { result[$0] }
    // Narrow triangles at a parting may fold under even this small lift.
    // Reduce only their offsets, rechecking neighbours after each pass.
    var offsets = Dictionary(uniqueKeysWithValues:bedSamples.map { ($0.vertex.position,allowance($0)) })
    for pass in 0..<8 {
      var tight = Set<V3>()
      for face in faces {
        let a = face[0], b = face[1], c = face[2]
        let normal = simd_cross(b-a,c-a)
        let p = a+offsets[a,default:.zero]
        let after = simd_cross(b+offsets[b,default:.zero]-p,c+offsets[c,default:.zero]-p)
        if simd_dot(normal,after) < 0.42*simd_length_squared(normal) {
          tight.formUnion(face)
        }
      }
      if tight.isEmpty { break }
      if pass == 7 { offsets.removeAll(); break }
      for p in tight { offsets[p,default:.zero] *= 0.5 }
    }
    func clearance(_ anchor: Sample) -> V3 { offsets[anchor.vertex.position,default:.zero] }
    var fitted = 0
    for strip in strips.values {
      guard strip.count == 4 else { return nil }
      let center = strip.reduce(V3.zero) { $0+$1.position }*0.25
      // The long braid has a few short cards sharing this UV range. Keep
      // the whole card untouched when it is not on the cap.
      guard strip.allSatisfy({ simd_distance_squared($0.position,center)<0.018*0.018 }) else { continue }
      var closest = Float.infinity
      var anchor = bedSamples[0]
      var patch = V3.zero
      for sample in bedSamples {
        let d = simd_distance_squared(sample.vertex.position,center)
        if d < closest { closest = d; anchor = sample }
        // Let neighbouring cards share the curvature of the scalp. Keep the
        // nearest point as the attachment, independent of the light response.
        if d < 0.018*0.018 {
          let w = 1-d/(0.018*0.018)
          patch += sample.vertex.normal*(w*w)
        }
      }
      guard closest < 0.028*0.028 else { continue }
      let n = anchor.vertex.normal
      let flow = simd_dot(patch,n)>0.01 ? simd_normalize(patch) : n
      let height = simd_dot(center-anchor.vertex.position,n)
      let t = strip.reduce(Float.zero) { $0+$1.uv.y }/(4*0.18)
      // Keep the short cards close to the bed at the exposed hairline.
      // Vary the crown lift in bind space so adjacent locks cluster in
      // small groups instead of forming a uniform second shell.
      let crown = simd_smoothstep(Float(0.12),0.72,anchor.root)
      let wave = sin(center.x*330 + center.z*148 + center.y*91)
      let relief: Float = 0.00012 + 0.00126*t
      let lift = min(height,relief*(0.44+crown*(0.44+0.12*wave)))
      // Apply one positive affine compression along the bed normal to the
      // entire lock. Fitting four corners independently can invert a face.
      for v in strip {
        let p = v.position
        let depth = simd_dot(p-center,n)
        let corrected = p+n*(lift-height-0.74*depth)+clearance(anchor)
        let normal = simd_normalize(flow*0.68+n*0.22+v.normal*0.10)
        let copy = SceneMesh.Vertex(position:corrected,normal:normal,uv:v.uv)
        result[p] = Sample(vertex:copy,head:anchor.head,root:anchor.root)
      }
      fitted += 1
    }
    guard fitted >= 480, result.count == fitted*4+bed.count else { return nil }
    for sample in bedSamples {
      let v = sample.vertex
      let raised = SceneMesh.Vertex(position:v.position+clearance(sample),normal:v.normal,
                                    uv:v.uv,tangent:v.tangent)
      result[v.position] = Sample(vertex:raised,head:sample.head,root:sample.root)
    }
    lockCount = fitted
    samples = result
    var fittedSkin = [V3:Float]()
    // The ear helix can be closer to a lock than the scalp itself, and
    // signed distance alone cannot separate these neighbouring surfaces.
    let earTop: Float = positions.contains(where: { $0.y > 1.72 }) ? 1.696 : 1.578
    for (p,value) in coverage {
      let depth = guide.distance(at:p) ?? 0.012
      let side = simd_smoothstep(Float(0.061),0.077,abs(p.x))
      let behindTemple = 1-simd_smoothstep(Float(0.072),0.096,p.z)
      let ear = side*behindTemple*(1-simd_smoothstep(earTop,earTop+0.012,p.y))
      let weight = value*(1-ear)*simd_smoothstep(Float(0.001),0.009,depth)
      if weight > 0 { fittedSkin[p] = weight }
    }
    undercoat = fittedSkin
  }
}
