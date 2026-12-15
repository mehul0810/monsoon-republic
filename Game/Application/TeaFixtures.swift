import simd

extension QuarterStreetscape {
  /// Original service details, contained on the existing counter and shelf.
  mutating func teaFixtures() {
    let brass = V3(0.56,0.30,0.086), dark = V3(0.078,0.054,0.039)
    // Recessed panel fronts, brass pulls and a narrow stone lip.
    for z: Float in [3.05,4.04,5.03,6.02,7.01,8.0] {
      for side: Float in [-1,1] {
        box([19.643,0.45,z+side*0.435],[0.016,0.465,0.029],.wood,dark)
        box([19.643,0.45+side*0.212,z],[0.016,0.028,0.855],.wood,dark)
        box([19.636,0.78,z+side*0.065],[0.036,0.027,0.026],.metal,brass)
      }
      box([19.622,0.78,z],[0.013,0.018,0.145],.metal,brass)
    }
    box([19.618,0.956,5.525],[0.006,0.006,6.0],.metal,brass)
    // Slatted draining board and three ribbed steel tumblers around the tap.
    box([19.99,1.012,3.46],[0.42,0.014,0.60],.metal,dark)
    for k in 0..<12 {
      box([19.99,1.025,3.19+Float(k)*0.049],[0.4,0.012,0.018],.metal,[0.34,0.32,0.29])
    }
    for (x,z) in [(Float(19.9),Float(3.35)),(20.06,3.52),(20.05,3.30)] {
      let rings: [(Float,Float)] = [(0.032,0),(0.034,0.006),(0.040,0.092),
                                    (0.043,0.094),(0.043,0.1),(0.039,0.1),(0.031,0.006)]
      for i in 0..<16 {
        func point(_ j: Int, _ ring: (Float,Float)) -> V3 {
          let a = Float(j)*Float.pi/8
          return [x+ring.0*cos(a),1.031+ring.1,z+ring.0*sin(a)]
        }
        for j in 1..<rings.count {
          let a = rings[j-1], b = rings[j]
          quad(point(i,a),point(i,b),point(i+1,b),point(i+1,a),.metal,
               j == 6 ? dark : [0.48,0.45,0.40])
        }
      }
    }
    // Edge trim and steel hanging rails, clear of the lamp housings.
    for y: Float in [1.44,2.22] {
      box([21.471,y,5.54],[0.012,0.011,6.04],.metal,brass)
    }
    for z: Float in [2.64,4.21,6.91,8.44] {
      box([21.696,1.99,z],[0.043,1.06,0.034],.metal,dark)
    }
  }
}
