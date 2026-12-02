import simd

enum BungalowBedding {
  static func quiltHeight(x: Float, z: Float) -> Float {
    let sideDrop = smoothStep(0.94,1.005,abs(x-43.025)) * 0.15
    let footDrop = smoothStep(5.13,5.237,z) * 0.17
    let folds = sin((x-42.10)*22 + sin(z*8)*0.62) * 0.006
    return 0.643 - max(sideDrop,footDrop) + folds
  }

  private static func smoothStep(_ a: Float, _ b: Float, _ value: Float) -> Float {
    let x = min(1,max(0,(value-a)/(b-a)))
    return x*x*(3-2*x)
  }

  static func cloth(into kit: inout QuarterStreetscape, x: ClosedRange<Float>,
                    z: ClosedRange<Float>, lift: Float, runner: Bool) {
    let columns = 28, rows = 22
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
        color = (row == 1 || row == 2 || row == rows-1 || row == rows-2)
          ? [0.58,0.52,0.41] : [0.29,0.23,0.16]
      } else {
        color = [0.62,0.67,0.62]
      }
      return QuarterVertex([px,py,pz],normal,[px*0.5,pz*0.5],color)
    }
    var triangles = [QuarterVertex]()
    triangles.reserveCapacity(columns*rows*6)
    for j in 0..<rows { for i in 0..<columns {
      let a = point(i,j), b = point(i,j+1), c = point(i+1,j+1), d = point(i+1,j)
      triangles.append(contentsOf:[a,b,c,a,c,d])
    }}
    kit.batches[.bungalowFabric,default:[]] += triangles
  }
}

extension QuarterStreetscape {
  mutating func bungalowBed() {
    bungalowRoundedBox([43.025,0.23,4.235],[2.04,0.32,2.02],radius:0.038,finish:.wood,color:[0.28,0.18,0.11])
    bungalowRoundedBox([43.025,0.43,4.225],[1.97,0.25,1.96],radius:0.075,finish:.bungalowFabric,color:[0.88,0.84,0.76])
    // Rolled mattress seam. Both layers remain inside the bed footprint.
    bungalowRoundedBox([43.025,0.412,4.225],[1.986,0.019,1.976],radius:0.009,finish:.bungalowFabric,color:[0.71,0.66,0.57])
    bungalowRoundedBox([43.025,0.92,3.245],[2.04,1.32,0.091],radius:0.044,finish:.wood,color:[0.32,0.21,0.14])
    for panel in 0..<7 {
      let x: Float = 42.194 + Float(panel)*0.277
      bungalowRoundedBox([x,0.947,3.306],[0.258,1.21,0.072],radius:0.035,
                         finish:.bungalowFabric,color:[0.43,0.39,0.32])
    }
    for x: Float in [42.54,43.51] {
      bungalowRoundedBox([x,0.604,3.52],[0.78,0.137,0.49],radius:0.066,
                         finish:.bungalowFabric,color:[0.93,0.90,0.83])
      bungalowRoundedBox([x,0.596,3.52],[0.79,0.009,0.49],radius:0.004,
                         finish:.bungalowFabric,color:[0.74,0.71,0.63])
    }
    BungalowBedding.cloth(into:&self,x:42.02...44.03,z:3.955...5.237,lift:0,runner:false)
  }
}
