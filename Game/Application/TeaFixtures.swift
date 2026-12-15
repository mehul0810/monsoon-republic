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
    urnTrim()
    urnBadge()
    // Edge trim and steel hanging rails, clear of the lamp housings.
    for y: Float in [1.44,2.22] {
      box([21.471,y,5.54],[0.012,0.011,6.04],.metal,brass)
    }
    for z: Float in [2.64,4.21,6.91,8.44] {
      box([21.696,1.99,z],[0.043,1.06,0.034],.metal,dark)
    }
  }

  /// A slatted transom above the shop shelves. Stays within the existing
  /// 25 mm interior finish margin and clear of the shelf lights and doors.
  mutating func serviceTransom(back: Float) {
    let timber = V3(0.18,0.075,0.031)
    let enamel = V3(0.025,0.084,0.071)
    let brass = V3(0.53,0.29,0.085)
    box([back-0.003,2.84,5.5],[0.004,0.68,6.72],.painted,enamel)
    for y: Float in [2.50,3.18] {
      box([back-0.014,y,5.5],[0.018,0.068,6.86],.wood,timber)
      box([back-0.024,y,5.5],[0.002,0.011,6.80],.metal,brass)
    }
    for j in 0...8 {
      let z = 2.14 + Float(j)*0.84
      box([back-0.014,2.84,z],[0.018,0.61,0.062],.wood,timber)
      if j == 8 { break }
      // Emit the three exposed faces only. Both ends meet the rails,
      // and the enamel backing hides each slat's rear face.
      for k in 1...7 {
        let center = z + Float(k)*0.105
        let slat = V3(0.37,0.175,0.062)
        let a = V3(back-0.005,2.534,center-0.0155)
        let b = V3(back-0.017,a.y,a.z)
        let c = V3(b.x,a.y,center+0.0155)
        let d = V3(a.x,a.y,c.z)
        let rise = V3(0,0.612,0)
        quad(a,b,b+rise,a+rise,.wood,slat)
        quad(b,c,c+rise,b+rise,.wood,slat)
        quad(c,d,d+rise,c+rise,.wood,slat)
      }
      // A continuous brass lozenge bridges the slats in each bay.
      func corner(_ index: Int, _ scale: Float) -> V3 {
        let a = Float(index % 4) * (.pi/2)
        return [back-0.018,2.84+0.312*scale*sin(a),z+0.42+0.396*scale*cos(a)]
      }
      for i in 0..<4 {
        quad(corner(i,1),corner(i+1,1),corner(i+1,0.87),corner(i,0.87),.metal,brass)
      }
    }
  }

  /// Original enamel sun badge, tilted with the taper on the copper shell.
  /// Seat the skirt inside the shell and keep the face off the tap centreline.
  mutating func urnBadge() {
    let gold = V3(0.86,0.52,0.16)
    let enamel = V3(0.013,0.109,0.097)
    let outward = simd_normalize(V3(-0.91,0,0.437))
    let u = V3(outward.z,0,-outward.x)
    let v = simd_normalize(V3(0,1,0) - outward * 0.05)
    let normal = simd_cross(u,v)
    let origin = V3(19.99,1.249,4.25) + outward * 0.222
    func point(_ i: Int, _ radius: Float, _ depth: Float) -> V3 {
      let a = Float(i % 24) * (.pi/12)
      let radial = u*cos(a) + v*sin(a)
      return origin + radial*radius + normal*depth
    }
    let rim: [(Float,Float)] = [
      (0.054,-0.012),(0.054,0.004),(0.051,0.007),(0.047,0.007),(0.045,0.005)
    ]
    for i in 0..<24 {
      for k in 1..<rim.count {
        let a = rim[k-1], b = rim[k]
        quad(point(i,a.0,a.1),point(i+1,a.0,a.1),point(i+1,b.0,b.1),point(i,b.0,b.1),.metal,gold)
      }
    }
    for i in stride(from: 0,to: 24,by: 2) {
      quad(point(i,0.045,0.005),point(i+1,0.045,0.005),point(i+2,0.045,0.005),
           point(i,0,0.005),.painted,enamel)
      quad(point(i,0,0.0056),point(i,0.039,0.0056),point(i+1,0.019,0.0056),
           point(i+2,0.039,0.0056),.metal,gold)
    }
  }

  /// Rolled ferrules around the existing turned copper profile, in metres.
  /// The bell-shaped edges turn the reflection gradually across each band.
  mutating func urnTrim() {
    let gold = V3(0.68,0.39,0.106)
    let bronze = V3(0.195,0.092,0.036)
    let profile: [(Float,Float)] = [
      (-0.009,-0.004),(-0.008,0.001),(-0.006,0.003),(-0.004,0.0035),
      (-0.003,0.002),(0.003,0.002),(0.004,0.0035),(0.006,0.003),
      (0.008,0.001),(0.009,-0.004)
    ]
    for (height,radius) in [(Float(1.115),Float(0.227)),(1.398,0.211)] {
      func point(_ segment: Int, _ ring: Int) -> V3 {
        let a = Float(segment % 48) * (.pi/24)
        let r = radius + profile[ring].1
        return [19.99 + cos(a)*r, height + profile[ring].0, 4.25 + sin(a)*r]
      }
      for s in 0..<48 {
        for j in 1..<profile.count {
          quad(point(s,j-1),point(s,j),point(s+1,j),point(s+1,j-1),
               .metal,j == 5 ? bronze : gold)
        }
      }
    }
  }
}
