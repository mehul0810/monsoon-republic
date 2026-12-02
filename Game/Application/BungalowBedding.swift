import simd

enum BungalowBedding {
  static func quiltHeight(x: Float, z: Float) -> Float {
    let side = smoothStep(0.975,1.075,abs(x-43.025))
    let foot = smoothStep(5.195,5.30,z)
    let drop: Float = 0.43
    let hem = max(side,foot)
    let folds = (sin((x-42.10)*8 + sin(z*4)*0.5) * 0.006
      + sin(z*6 + x*2.4) * 0.003) * (1-hem*0.55)
    let drape = hem * (drop + 0.014*sin(z*6.1+x*3.2))
    return 0.625 - drape + folds
  }

  private static func smoothStep(_ a: Float, _ b: Float, _ value: Float) -> Float {
    let x = min(1,max(0,(value-a)/(b-a)))
    return x*x*(3-2*x)
  }

  static func cloth(into kit: inout QuarterStreetscape, x: ClosedRange<Float>,
                    z: ClosedRange<Float>, lift: Float, runner: Bool) {
    let columns = 48, rows = 32
    func point(_ col: Int, _ row: Int) -> QuarterVertex {
      let u = Float(col)/Float(columns), v = Float(row)/Float(rows)
      let px = x.lowerBound + (x.upperBound - x.lowerBound)*u
      let pz = z.lowerBound + (z.upperBound - z.lowerBound)*v
      let py = quiltHeight(x:px,z:pz) + lift
      let dx = (quiltHeight(x:px+0.001,z:pz)-quiltHeight(x:px-0.001,z:pz))*500
      let dz = (quiltHeight(x:px,z:pz+0.001)-quiltHeight(x:px,z:pz-0.001))*500
      let normal = simd_normalize(V3(-dx,1,-dz))
      let color: V3
      if runner {
        color = [0.28,0.30,0.20]
      } else {
        color = [0.91,0.88,0.80]
      }
      return QuarterVertex([px,py,pz],normal,[px*0.5,pz*0.5],color)
    }
    var triangles = [QuarterVertex]()
    triangles.reserveCapacity(columns*rows*6)
    for j in 0..<rows { for i in 0..<columns {
      let a = point(i,j), b = point(i,j+1), c = point(i+1,j+1), d = point(i+1,j)
      triangles.append(contentsOf:[a,b,c,a,c,d])
    }}
    let finish: QuarterStreetscape.Finish = runner ? .bedroomThrow : .bedroomDuvet
    kit.batches[finish,default:[]] += triangles
    if runner {
      // Individual yarn fringes fall from each end of the laid-out throw.
      for index in 0..<24 {
        let pz = z.lowerBound + (z.upperBound-z.lowerBound) * (Float(index)+0.5) / 24
        for px in [x.lowerBound,x.upperBound] {
          let top = quiltHeight(x:px,z:pz) + lift
          let lean: Float = px < 43 ? -0.018 : 0.018
          kit.quad([px,top,pz-0.003], [px+lean,top-0.06,pz-0.003],
                   [px+lean,top-0.06,pz+0.003], [px,top,pz+0.003],
                   .bedroomThrow,[0.23,0.25,0.16])
        }
      }
    }
  }
}

extension QuarterStreetscape {
  mutating func bungalowBed() {
    var bed = QuarterStreetscape()
    bed.bungalowBedContents()
    bed.placeBedroomBed()
    for (finish, vertices) in bed.batches {
      batches[finish, default: []].append(contentsOf: vertices)
    }
  }

  /// Reorient the bed and its removable textiles together so the headboard
  /// meets the south wall. The common transform keeps the two runner states
  /// precisely aligned with the mattress.
  mutating func placeBedroomBed() {
    for finish in Array(batches.keys) {
      guard var vertices = batches[finish] else { continue }
      for index in vertices.indices {
        vertices[index].p.x += 1.275
        vertices[index].p.z = 11.0 - vertices[index].p.z
        vertices[index].n.z = -vertices[index].n.z
      }
      for index in stride(from: 0, to: vertices.count, by: 3) {
        vertices.swapAt(index + 1, index + 2)
      }
      batches[finish] = vertices
    }
  }

  private mutating func bungalowBedContents() {
    // Flat woven rug provides a soft edge at the side and foot of the bed.
    bungalowRoundedBox([43.03,0.071,4.72],[3.34,0.014,2.76],radius:0.005,
                       finish:.bedroomRug,color:[0.62,0.55,0.43])

    bungalowRoundedBox([43.025,0.165,4.235],[1.84,0.17,1.84],radius:0.025,finish:.wood,color:[0.43,0.28,0.15])
    bungalowRoundedBox([43.025,0.30,4.225],[1.84,0.12,1.84],radius:0.025,finish:.wood,color:[0.38,0.24,0.12])
    bungalowRoundedBox([43.025,0.46,4.225],[1.97,0.29,1.96],radius:0.075,finish:.bungalowFabric,color:[0.88,0.84,0.76])
    // Rolled mattress seam. Both layers remain inside the bed footprint.
    bungalowRoundedBox([43.025,0.412,4.225],[1.986,0.019,1.976],radius:0.009,finish:.bungalowFabric,color:[0.71,0.66,0.57])
    bungalowRoundedBox([43.025,0.92,3.245],[2.04,1.32,0.091],radius:0.044,finish:.bungalowFabric,color:[0.48,0.43,0.36])
    bungalowHeadboardFlutes()
    for x: Float in [42.54,43.51] { bungalowPillow(centerX:x) }
    BungalowBedding.cloth(into:&self,x:41.95...44.10,z:3.955...5.30,lift:0,runner:false)

    // Floating oak bedside drawers, aligned with the headboard and their
    // separate collision footprints. The dark reveal defines each drawer.
    for x: Float in [41.64,44.40] {
      bungalowRoundedBox([x,0.48,3.65],[0.50,0.22,0.55],radius:0.014,
                         finish:.wood,color:[0.43,0.28,0.15])
      box([x,0.492,3.93],[0.45,0.013,0.008],.wood,[0.24,0.15,0.085])
      box([x,0.605,3.65],[0.51,0.024,0.56],.bungalowOak,[0.56,0.39,0.23])
      // Warm bronze arm and a small cylindrical reading light.
      bungalowRoundedBox([x,1.33,3.20],[0.13,0.13,0.04],radius:0.025,
                         finish:.metal,color:[0.30,0.23,0.14])
      bungalowRoundedBox([x,1.33,3.33],[0.028,0.028,0.25],radius:0.012,
                         finish:.metal,color:[0.38,0.28,0.16])
      bungalowRoundedBox([x,1.28,3.46],[0.09,0.15,0.09],radius:0.027,
                         finish:.metal,color:[0.29,0.22,0.13])
      box([x,1.199,3.46],[0.065,0.008,0.065],.bungalowLamp,[0.98,0.76,0.43])
    }
    // A book and ceramic mug supply a lived-in scale on the near drawer.
    bungalowRoundedBox([41.64,0.635,3.70],[0.25,0.028,0.19],radius:0.006,
                       finish:.painted,color:[0.20,0.24,0.19])
    box([41.64,0.652,3.70],[0.23,0.006,0.17],.painted,[0.76,0.72,0.62])
    bungalowBedsideMug()
    bungalowBedsideVase()
  }

  /// The narrow padded channels share the backing rather than carrying hidden
  /// box faces. Curved normals preserve the light across each sewn channel.
  private mutating func bungalowHeadboardFlutes() {
    var vertices = [QuarterVertex]()
    vertices.reserveCapacity(20*8*6)
    for panel in 0..<20 {
      let left: Float = 42.021 + Float(panel)*0.1005
      func vertex(_ step: Int, _ y: Float) -> QuarterVertex {
        let u = Float(step)/8
        let x = left + u*0.098
        let z = 3.292 + 0.038*sin(.pi*u)
        let slope = 0.038 * Float.pi / 0.098 * cos(.pi*u)
        let normal = simd_normalize(V3(-slope,0,1))
        return QuarterVertex([x,y,z],normal,[x*0.5,y*0.5],[0.61,0.56,0.48])
      }
      for step in 0..<8 {
        let a = vertex(step,0.342), b = vertex(step+1,0.342)
        let c = vertex(step+1,1.552), d = vertex(step,1.552)
        vertices.append(contentsOf:[a,b,c,a,c,d])
      }
    }
    batches[.bungalowFabric,default:[]] += vertices
  }

  /// Curved pillow surfaces lean into the headboard and taper toward pinched
  /// corners. The top and underside meet continuously around the perimeter.
  private mutating func bungalowPillow(centerX: Float) {
    let columns = 20, rows = 16
    func point(_ u: Float, _ v: Float, top: Bool) -> V3 {
      let bulge = sin(.pi*u) * sin(.pi*v)
      let taper = 1 - 0.10 * pow(abs(2*v-1),3)
      let puckers = sin(u*39 + v*12) * (1-bulge) * 0.006
      let x = centerX + (u-0.5) * 0.80 * taper
      let z = 3.34 + v*0.58 + puckers
      let y = top ? 0.59 + (1-v)*0.23 + 0.10*bulge + puckers
                  : 0.55 + (1-v)*0.17 - 0.025*bulge
      return [x,y,z]
    }
    func vertex(_ u: Float, _ v: Float, top: Bool) -> QuarterVertex {
      let epsilon: Float = 0.001
      let a = point(max(0,u-epsilon),v,top:top)
      let b = point(min(1,u+epsilon),v,top:top)
      let c = point(u,max(0,v-epsilon),top:top)
      let d = point(u,min(1,v+epsilon),top:top)
      let normal = simd_normalize(simd_cross(d-c,b-a)) * (top ? 1 : -1)
      let p = point(u,v,top:top)
      return QuarterVertex(p,normal,[p.x*0.5,p.z*0.5],[0.92,0.88,0.80])
    }
    var vertices = [QuarterVertex]()
    vertices.reserveCapacity(columns*rows*12)
    for j in 0..<rows { for i in 0..<columns {
      let u = Float(i)/Float(columns), v = Float(j)/Float(rows)
      let un = Float(i+1)/Float(columns), vn = Float(j+1)/Float(rows)
      for top in [true,false] {
        let a = vertex(u,v,top:top), b = vertex(u,vn,top:top)
        let c = vertex(un,vn,top:top), d = vertex(un,v,top:top)
        vertices.append(contentsOf: top ? [a,b,c,a,c,d] : [a,c,b,a,d,c])
      }
    }}
    batches[.bungalowFabric,default:[]] += vertices
    for edge in 0..<4 {
      for index in 0..<20 {
        let t = Float(index)/20, next = Float(index+1)/20
        func uv(_ value: Float) -> (Float,Float) {
          switch edge {
          case 0: return (value,0)
          case 1: return (value,1)
          case 2: return (0,value)
          default: return (1,value)
          }
        }
        let (u,v) = uv(t), (un,vn) = uv(next)
        quad(point(u,v,top:true),point(u,v,top:false),point(un,vn,top:false),
             point(un,vn,top:true),.bungalowFabric,[0.83,0.79,0.71])
      }
    }
  }

  private mutating func bungalowBedsideMug() {
    let center = V3(41.66,0.656,3.70)
    let ceramic: V3 = [0.87,0.84,0.75]
    for i in 0..<24 {
      let a = Float(i) * 2 * .pi / 24, b = Float(i+1) * 2 * .pi / 24
      func ring(_ angle: Float, _ radius: Float, _ y: Float) -> V3 {
        center + V3(cos(angle)*radius,y,sin(angle)*radius)
      }
      quad(ring(a,0.042,0),ring(b,0.042,0),ring(b,0.050,0.09),ring(a,0.050,0.09),.bungalowCeramic,ceramic)
      quad(ring(a,0.050,0.09),ring(b,0.050,0.09),ring(b,0.039,0.09),ring(a,0.039,0.09),.bungalowCeramic,ceramic)
      quad(ring(a,0.039,0.09),ring(b,0.039,0.09),ring(b,0.036,0.065),ring(a,0.036,0.065),.bungalowCeramic,ceramic*0.72)
    }
    // The handle is a small round section swept around a vertical loop.
    for i in 0..<16 { for j in 0..<6 {
      func handle(_ segment: Int, _ side: Int) -> V3 {
        let a = Float(segment)*2 * .pi/16, b = Float(side)*2 * .pi/6
        let r: Float = 0.036 + 0.008*cos(b)
        return center + V3(0.057+r*cos(a),0.049+r*sin(a),0.008*sin(b))
      }
      quad(handle(i,j),handle(i+1,j),handle(i+1,j+1),handle(i,j+1),.bungalowCeramic,ceramic)
    }}
  }

  private mutating func bungalowBedsideVase() {
    let center = V3(44.40,0.618,3.71)
    let profile: [(Float,Float)] = [(0,0.045),(0.025,0.070),(0.10,0.073),
                                    (0.17,0.050),(0.19,0.027),(0.22,0.026)]
    for segment in 0..<20 {
      let a = Float(segment) * 2 * .pi / 20
      let b = Float(segment+1) * 2 * .pi / 20
      func ring(_ angle: Float, _ level: (Float,Float)) -> V3 {
        center + V3(cos(angle)*level.1,level.0,sin(angle)*level.1)
      }
      for index in 0..<(profile.count-1) {
        quad(ring(a,profile[index]),ring(b,profile[index]),ring(b,profile[index+1]),
             ring(a,profile[index+1]),.bungalowCeramic,[0.68,0.64,0.53])
      }
    }
    let root = center + V3(0,0.20,0)
    let ends: [V3] = [
      root + V3(-0.15,0.32,-0.025), root + V3(0.13,0.35,0.01),
      root + V3(0.04,0.43,-0.08), root + V3(-0.06,0.29,0.11),
      root + V3(0.15,0.24,0.08),
    ]
    for (index,end) in ends.enumerated() {
      let axis = simd_normalize(end-root)
      let side = simd_normalize(simd_cross(axis,V3(0,0,1))) * 0.0035
      let depth = simd_normalize(simd_cross(axis,side)) * 0.0035
      for (a,b): (V3,V3) in [(side,depth),(depth,-side),(-side,-depth),(-depth,side)] {
        quad(root+a,root+b,end+b,end+a,.wood,[0.23,0.28,0.12])
      }
      let sideDirection: Float = index.isMultiple(of:2) ? -1 : 1
      for fraction: Float in [0.58,0.82] {
        let base = root + (end-root)*fraction
        let tip = base + V3(sideDirection*0.10,0.055,0.025)
        let width = V3(0,0.012,0.025)
        quad(base,base+(tip-base)*0.5+width,tip,base+(tip-base)*0.5-width,
             .painted,[0.22,0.34,0.15])
      }
    }
  }
}
