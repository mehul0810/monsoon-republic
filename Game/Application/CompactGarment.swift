import AegisCore
import simd

/// Import-time repair of the two approved reductions' garment masks.
/// Match across pack and UV splits by exact bind position. A changed topology
/// or failed engine validation leaves the original actor intact.
enum CompactGarment {
  private typealias Point = SIMD3<Float>
  private struct Edge: Hashable {
    let a, b: Point
    init(_ x: Point, _ y: Point) {
      let forward = (x.x,x.y,x.z) < (y.x,y.y,y.z)
      a = forward ? x : y
      b = forward ? y : x
    }
  }

  private struct Surface {
    var edges = [Edge:Int]()
    var weights = [Point:SkinBinding.Influences]()
    var triangles = [[Point]]()

    mutating func add(_ binding: SkinBinding, _ range: Range<Int>) -> Bool {
      let mesh = binding.mesh
      for i in stride(from:range.lowerBound,to:range.upperBound,by:3) {
        var points = [Point]()
        for j in i..<(i+3) {
          let index = Int(mesh.indices[j])
          let p = mesh.vertices[index].position
          let w = binding.influences[index]
          if let old = weights[p], old != w { return false }
          weights[p] = w
          points.append(p)
        }
        for k in 0..<3 { edges[Edge(points[k],points[(k+1)%3]),default:0] += 1 }
        triangles.append(points)
      }
      return true
    }

    var boundary: Set<Point> {
      var result = Set<Point>()
      for (edge,count) in edges where count == 1 {
        result.insert(edge.a)
        result.insert(edge.b)
      }
      return result
    }

    func nextRing(_ visited: Set<Point>) -> Set<Point> {
      var result = Set<Point>()
      for edge in edges.keys {
        if visited.contains(edge.a) { result.insert(edge.b) }
        if visited.contains(edge.b) { result.insert(edge.a) }
      }
      return result.subtracting(visited)
    }
  }

  // The outer fabric still follows the original triangle cut even after the
  // skin seam is fitted. Work on paired fold/shell samples, leaving the seam,
  // cuffs and pocket alone. The keys are bind positions across UV splits.
  private static func easeEdges(_ shirt: Surface, high: Bool, neckFold: Set<Point>,
                                neckShell: Set<Point>, moved: [Point:Point]) -> [Point:Point] {
    let hem = shirt.boundary.filter { $0.y < (high ? 0.95 : 0.90) }
    guard hem.count == 36 else { return [:] }
    let hemFold = shirt.nextRing(hem)
    let hemShell = shirt.nextRing(hem.union(hemFold))
    guard hemFold.count == 36, hemShell.count == 36 else { return [:] }

    var shifts = [Point:Point]()
    for (fold, shell, neckline) in [(hemFold,hemShell,false),(neckFold,neckShell,true)] {
      var neighbors = [Point:[Point]]()
      var paired = [Point:Point]()
      for edge in shirt.edges.keys {
        let a = edge.a, b = edge.b
        if fold.contains(a) && fold.contains(b) {
          neighbors[a,default:[]].append(b)
          neighbors[b,default:[]].append(a)
        } else if shirt.weights[a] == shirt.weights[b] {
          if fold.contains(a) && shell.contains(b) { paired[a] = b }
          if fold.contains(b) && shell.contains(a) { paired[b] = a }
        }
      }
      guard paired.count == fold.count, Set(paired.values) == shell,
            fold.allSatisfy({ neighbors[$0]?.count == 2 }) else { return [:] }
      // Separate input and output for each pass. The result must be
      // independent of dictionary traversal and identical at UV duplicates.
      var smooth = paired
      for _ in 0..<5 {
        let last = smooth
        for p in fold {
          guard let n = neighbors[p], let a = last[n[0]], let b = last[n[1]], let q = last[p] else { return [:] }
          smooth[p] = q*0.45 + (a+b)*0.275
        }
      }
      for (p,q) in paired {
        guard let target = smooth[p] else { return [:] }
        let amount: Float = neckline
          ? simd_smoothstep(0.06,0.09,q.z)*(1-simd_smoothstep(0.10,0.12,abs(q.x))) : 1
        guard amount > 0 else { continue }
        var shift = (target-q)*amount
        if !neckline { shift *= Point(0.26,1,0.26) }
        shift *= min(1,0.015/max(0.00001,simd_length(shift)))
        shifts[q] = shift
        shifts[p] = shift * (neckline ? 0.42 : 1)
      }
    }
    let affected = shirt.triangles.filter { $0.contains { shifts[$0] != nil } }
    // Back off at narrow corners. Never invert an adjacent face to obtain a
    // straighter contour, even on a reduction with the same vertex counts.
    for _ in 0..<8 {
      var tight = Set<Point>()
      for f in affected {
        let a = f.map { moved[$0] ?? $0 }
        let b = (0..<3).map { a[$0] + (shifts[f[$0]] ?? .zero) }
        let old = simd_cross(a[1]-a[0],a[2]-a[0])
        let new = simd_cross(b[1]-b[0],b[2]-b[0])
        if simd_dot(new,old) < 0.25*simd_length_squared(old) {
          for p in f where shifts[p] != nil { tight.insert(p) }
        }
      }
      if tight.isEmpty { return shifts }
      for p in tight { shifts[p]? *= 0.5 }
    }
    return [:]
  }

  struct Dressed {
    let bindings: [SkinBinding]
    // Physical arc length of the narrow woven edge, in metres.
    let trim: [V3:Float]
  }

  /// Refit the return on the inside of each neckline. The middle ring
  /// of the exported cloth dives through the shoulder, up to 7 cm from
  /// the span between its matching skin and shell samples. Each of the
  /// three rings shares a unique set of joint weights around this seam.
  static func dressed(_ parts: [SkinBinding], highSockets high: Bool) -> Dressed? {
    guard parts.count == 5, parts.allSatisfy({ $0.skeleton.joints.count == 52 }) else { return nil }
    var skin = Surface(), shirt = Surface()
    for part in parts {
      for sub in part.mesh.submeshes {
        switch sub.material.rawValue {
        case 0,1: guard skin.add(part,sub.indexRange) else { return nil }
        case 3: guard shirt.triangles.isEmpty, shirt.add(part,sub.indexRange) else { return nil }
        default: break
        }
      }
    }
    let count = high ? 68 : 72
    guard shirt.triangles.count == (high ? 2100 : 2098) else { return nil }
    let height: ClosedRange<Float> = high ? 1.36...1.5 : 1.26...1.39
    let neck = skin.boundary.filter { height.contains($0.y) && abs($0.x) < 0.16 }
    let boundary = shirt.boundary
    guard neck.count == count, boundary.count <= 256 else { return nil }
    // The two tiny missing shoulder faces also have boundary edges.
    // Only the true rim is inset exactly 3 mm from the skin.
    var line = [Point:Point]()
    for q in neck {
      let matches = boundary.filter { shirt.weights[$0] == skin.weights[q] && abs(simd_distance($0,q)-0.003) < 0.000002 }
      guard matches.count == 1, let p = matches.first else { return nil }
      line[p] = q
    }
    let rim = Set(line.keys)
    guard rim.count == count else { return nil }
    let fold = shirt.nextRing(rim)
    let shell = shirt.nextRing(rim.union(fold))
    guard fold.count == count, shell.count == count else { return nil }

    var along = [Point:Point](), reverse = [Point:Point]()
    for f in shirt.triangles {
      for j in 0..<3 {
        let a = f[j], b = f[(j+1)%3]
        if rim.contains(a), rim.contains(b) {
          guard along[a] == nil, reverse[b] == nil, shirt.edges[Edge(a,b)] == 1 else { return nil }
          along[a] = b
          reverse[b] = a
        }
      }
    }

    var moved = [Point:Point]()
    var fittedRing = Set<Point>(), refitNormals = shell
    var turn = [Point:Point](), outer = [Point:Point]()
    var cornerHoles = 0
    for p in rim {
      guard let w = shirt.weights[p] else { return nil }
      let middle = fold.filter { shirt.weights[$0] == w }
      let outside = shell.filter { shirt.weights[$0] == w }
      guard middle.count == 1, outside.count == 1,
            let q = line[p], let r = middle.first, let s = outside.first,
            shirt.edges[Edge(p,r)] == 2, let edge = shirt.edges[Edge(r,s)], edge == 1 || edge == 2,
            simd_dot(simd_normalize(q-p),simd_normalize(s-p)) > 0.85 else { return nil }
      let mid = (p+q)*0.5
      if edge == 1 { cornerHoles += 1 }
      turn[p] = r
      outer[p] = s
      moved[p] = mid
      moved[q] = mid
      fittedRing.insert(mid)
    }
    guard cornerHoles == (high ? 0 : 2), fittedRing.count == count, Set(turn.values) == fold, Set(outer.values) == shell else { return nil }
    // Ease the stair-steps of the mask along the original loop, moving
    // the skin and cloth together. First even out the corners
    // of the original stepped contour.
    let measured = moved
    for p in rim {
      guard let prev = reverse[p], let next = along[p], let q = line[p],
            let a = measured[prev], let b = measured[next], let mid = measured[p] else { return nil }
      let eased = mid + ((a+b)*0.5-mid)*0.32
      guard simd_distance(eased,mid) < 0.0065 else { return nil }
      moved[mid] = eased
      moved[p] = eased
      moved[q] = eased
    }
    // A second pass uses the relative edge lengths so short intervals
    // do not pull the whole neckline sideways. Cap total travel from the
    // measured midpoint. Near narrow shoulders, back off locally to keep
    // the adjoining skin faces oriented and clear of zero area.
    var proposal = [Point:Point]()
    for p in rim {
      guard let prev = reverse[p], let next = along[p],
            let a = moved[prev], let b = moved[next], let start = moved[p],
            let center = measured[p] else { return nil }
      let left = simd_distance(a,start), right = simd_distance(start,b)
      guard left > 0.00001, right > 0.00001 else { return nil }
      let target = a + (b-a)*(left/(left+right))
      let change = start + (target-start)*0.56 - center
      proposal[p] = center + change*min(1,0.00649/max(0.00001,simd_length(change)))
    }
    let back = Dictionary(uniqueKeysWithValues:line.map { ($0.value,$0.key) })
    let adjacent = skin.triangles.filter { tri in tri.contains { back[$0] != nil } }
    for pass in 0...5 {
      var tight = Set<Point>()
      for f in adjacent {
        let old = simd_cross(f[1]-f[0],f[2]-f[0])
        let tri = f.map { v in back[v].flatMap { proposal[$0] } ?? v }
        let now = simd_cross(tri[1]-tri[0],tri[2]-tri[0])
        if simd_dot(now,old) < 0.21*simd_length_squared(old) {
          for v in f { if let p = back[v] { tight.insert(p) } }
        }
      }
      if tight.isEmpty { break }
      guard pass < 5 else { return nil }
      for p in tight {
        guard let current = proposal[p], let safe = moved[p] else { return nil }
        proposal[p] = (current+safe)*0.5
      }
    }
    for (p,point) in proposal {
      guard let q = line[p], let center = measured[p] else { return nil }
      moved[p] = point
      moved[q] = point
      moved[center] = point
    }
    for p in rim {
      guard let prev = reverse[p], let next = along[p], let a = moved[prev], let b = moved[next],
            let start = moved[p], let q = line[p], let neighbor = line[next],
            let middle = turn[p], let end = outer[p], skin.edges[Edge(q,neighbor)] == 1 else { return nil }
      let tangent = b-a, across = end-start
      let normal = simd_cross(tangent,across)
      guard simd_length_squared(normal) > 1e-12 else { return nil }
      let lift = min(0.003,simd_length(across)*0.14)
      let rolled = start+across*0.42+simd_normalize(normal)*lift
      guard simd_distance(middle,rolled) <= 0.075 else { return nil }
      moved[middle] = rolled
    }
    if let rig = parts.first?.skeleton, RegionalLead(rig:rig) != nil {
      let shifts = easeEdges(shirt, high:high, neckFold:fold, neckShell:shell, moved:moved)
      for (p,change) in shifts {
        moved[p] = (moved[p] ?? p) + change
        refitNormals.insert(p)
      }
    }
    // Address trim by its final bind position, including UV duplicates.
    var trim = [Point:Float]()
    for p in rim {
      guard let a = moved[p], let t = turn[p], let b = moved[t], let end = outer[p] else { return nil }
      let c = moved[end] ?? end
      trim[a] = 0
      trim[b] = simd_distance(a,b)
      trim[c] = simd_distance(a,b)+simd_distance(b,c)
    }
    refitNormals.formUnion(fittedRing)
    refitNormals.formUnion(rim)
    refitNormals.formUnion(fold)

    // Apply the compact reduction's separate waist and shoulder repair first.
    // Sum the final oriented faces across pack/UV duplicates for this band only.
    guard let source = high ? parts : fitted(parts,compact:true) else { return nil }
    var out = [SkinBinding]()
    var visibleTrim = [Point:Float]()
    for part in source {
      let mesh = part.mesh
      var v = mesh.vertices, changed = false
      for sub in mesh.submeshes where sub.material.rawValue == 0 || sub.material.rawValue == 3 {
        let cloth = sub.material.rawValue == 3
        var normals = [Point:Point]()
        if cloth {
          for k in stride(from:sub.indexRange.lowerBound,to:sub.indexRange.upperBound,by:3) {
            let tri = mesh.indices[k..<(k+3)].map { mesh.vertices[Int($0)].position }
            guard tri.contains(where:refitNormals.contains) else { continue }
            let xyz = tri.map { moved[$0] ?? $0 }
            let normal = simd_cross(xyz[1]-xyz[0],xyz[2]-xyz[0])
            guard simd_length_squared(normal) > 1e-10 else { return nil }
            for p in tri where refitNormals.contains(p) {
              normals[p,default:.zero] += normal
            }
          }
        }
        for raw in Set(mesh.indices[sub.indexRange]) {
          let i = Int(raw), vertex = mesh.vertices[i], p = vertex.position
          if cloth, let arc = trim[moved[p] ?? p] { visibleTrim[moved[p] ?? p] = arc }
          guard moved[p] != nil || normals[p] != nil else { continue }
          var n = vertex.normal
          if let sum = normals[p] {
            guard simd_length_squared(sum)>1e-12 else { return nil }
            n = simd_normalize(sum)
          }
          v[i] = .init(position:moved[p] ?? p,normal:n,uv:vertex.uv,tangent:vertex.tangent)
          changed = true
        }
      }
      guard changed else { out.append(part); continue }
      guard let adjusted = SceneMesh(vertices:v,indices:mesh.indices,materials:mesh.materials,submeshes:mesh.submeshes),
            let binding = SkinBinding(skeleton:part.skeleton,mesh:adjusted,influences:part.influences) else { return nil }
      out.append(binding)
    }
    // Compact shoulder repair retires two outer vertices. Do not attach
    // trim data to samples no longer referenced by the draw indices.
    guard visibleTrim.count == 3*count-cornerHoles else { return nil }
    return Dressed(bindings:out,trim:visibleTrim)
  }

  static func fitted(_ parts: [SkinBinding], compact: Bool) -> [SkinBinding]? {
    guard compact, parts.count == 5, parts.allSatisfy({ $0.skeleton.joints.count == 52 }) else { return nil }
    var skin = Surface(), shirt = Surface()
    for part in parts {
      for sub in part.mesh.submeshes {
        switch sub.material.rawValue {
        case 0,1: guard skin.add(part,sub.indexRange) else { return nil }
        case 3: guard shirt.triangles.isEmpty, shirt.add(part,sub.indexRange) else { return nil }
        default: break
        }
      }
    }
    guard shirt.triangles.count == 2098 else { return nil }
    let bodyEdge = skin.boundary, clothEdge = shirt.boundary
    let collar = bodyEdge.filter { $0.y > 1.26 && $0.y < 1.39 && abs($0.x) < 0.15 }
    let waist = bodyEdge.filter { (0.934...0.993).contains($0.y) &&
      (0.137...0.159).contains(abs($0.x)) && (0.029...0.083).contains($0.z) }
    guard collar.count == 72, waist.count == 16, clothEdge.count <= 256 else { return nil }

    // The return was inset exactly 3 mm along the skin normal. Require a
    // one-to-one match with identical weights and the same boundary edges.
    var paired = [Point:Point]()
    for p in collar.union(waist) {
      let matches = clothEdge.filter {
        abs(simd_distance(p,$0) - 0.003) < 0.000002 && skin.weights[p] == shirt.weights[$0]
      }
      guard matches.count == 1, let q = matches.first else { return nil }
      paired[p] = q
    }
    guard Set(paired.values).count == 88 else { return nil }
    var matched = 0
    for (edge,count) in skin.edges where count == 1 {
      guard let a = paired[edge.a], let b = paired[edge.b] else { continue }
      guard shirt.edges[Edge(a,b)] == 1 else { return nil }
      matched += 1
    }
    guard matched == 88 else { return nil }

    // Meet halfway. Moving just the cloth by the full offset would fold
    // one of the narrow triangles back over the shoulder.
    var moved = [Point:Point]()
    for p in collar {
      guard let q = paired[p] else { return nil }
      let mid = (p+q)*0.5
      moved[p] = mid
      moved[q] = mid
    }

    // Two isolated flank patches were classified as arms. Recover the
    // existing shell behind both folds using the original weight signatures.
    let inner = Set(waist.compactMap { paired[$0] })
    let fold = shirt.nextRing(inner)
    let returns = inner.union(fold)
    let shell = shirt.nextRing(returns)
    guard fold.count == 16, shell.count == 16 else { return nil }
    var replacement = [Point:Point]()
    var torso = [Point:SkinBinding.Influences]()
    for p in waist {
      guard let w = skin.weights[p] else { return nil }
      let matches = shell.filter { shirt.weights[$0] == w }
      guard matches.count == 1, let q = matches.first, simd_distance(p,q) < 0.07,
            Set([w.jointIndices.x,w.jointIndices.y]) == [1,2],
            w.weights.x + w.weights.y > 0.5 else { return nil }
      let pelvis = w.jointIndices.x == 1 ? w.weights.x : w.weights.y
      let ratio = pelvis / (w.weights.x + w.weights.y)
      guard let weights = SkinBinding.Influences(jointIndices:[1,2,0,0], weights:[ratio,1-ratio,0,0])
      else { return nil }
      torso[q] = weights
      replacement[p] = q
    }
    guard torso.count == 16 else { return nil }

    // Two sub-minimum shoulder triangles were omitted during export.
    // Collapse only their measured shortest edges, never a generic hole.
    let left = Point(-0.124011,1.346599,0.073416)
    let alternate = Point(-0.124011,1.346598,0.073416)
    let corners: [Point:Point] = [
      [0.124431,1.347029,0.074320]:[0.125348,1.348220,0.073764],
      [-0.124596,1.347860,0.073091]:clothEdge.contains(left) ? left : alternate
    ]
    for (a,b) in corners {
      guard shirt.edges[Edge(a,b)] == 1, simd_distance(a,b) < 0.002,
            clothEdge.contains(where: { shirt.edges[Edge(a,$0)] == 1 && shirt.edges[Edge(b,$0)] == 1 })
      else { return nil }
    }

    let patches = skin.triangles.filter { $0.contains(where:waist.contains) }
    guard patches.count == 12, patches.allSatisfy({ $0.allSatisfy(waist.contains) }) else { return nil }
    var output = [SkinBinding]()
    var dropped = 0, collapsed = 0
    for part in parts {
      let mesh = part.mesh
      guard mesh.submeshes.contains(where: { [0,3].contains($0.material.rawValue) }) else {
        output.append(part)
        continue
      }
      var vertices = mesh.vertices, influences = part.influences
      var indices = [UInt16](), surfaces = [SceneMesh.Submesh]()
      for sub in mesh.submeshes {
        let start = indices.count, slot = sub.material.rawValue
        if slot == 0 || slot == 3 {
          var shellIndex = [Point:UInt16]()
          for index in mesh.indices[sub.indexRange] {
            let i = Int(index), v = mesh.vertices[i], p = v.position
            if let pos = moved[p] {
              vertices[i] = .init(position:pos,normal:v.normal,uv:v.uv,tangent:v.tangent)
            }
            if slot == 3, let w = torso[p] {
              influences[i] = w
              shellIndex[p] = index
            }
          }
          for i in stride(from:sub.indexRange.lowerBound,to:sub.indexRange.upperBound,by:3) {
            let ids = mesh.indices[i..<(i+3)]
            let pts = ids.map { mesh.vertices[Int($0)].position }
            if slot == 0 && waist.contains(pts[0]) { continue }
            if slot == 3 {
              if pts.contains(where:returns.contains) { dropped += 1; continue }
              if let source = pts.first(where: { corners[$0] != nil }), let target = corners[source] {
                if pts.contains(target) { collapsed += 1; continue }
                guard let j = mesh.indices[sub.indexRange].first(where: { mesh.vertices[Int($0)].position == target })
                else { return nil }
                indices.append(contentsOf:ids.map { mesh.vertices[Int($0)].position == source ? j : $0 })
                continue
              }
            }
            indices.append(contentsOf:ids)
          }
          if slot == 3 {
            for patch in patches {
              for p in patch {
                guard let q = replacement[p], let index = shellIndex[q] else { return nil }
                indices.append(index)
              }
            }
          }
        } else { indices.append(contentsOf:mesh.indices[sub.indexRange]) }
        guard let range = SceneMesh.Submesh(indexRange:start..<indices.count,material:sub.material)
        else { return nil }
        surfaces.append(range)
      }
      guard let updated = SceneMesh(vertices:vertices,indices:indices,materials:mesh.materials,submeshes:surfaces),
            let binding = SkinBinding(skeleton:part.skeleton,mesh:updated,influences:influences)
      else { return nil }
      output.append(binding)
    }
    return dropped == 64 && collapsed == 2 ? output : nil
  }
}
