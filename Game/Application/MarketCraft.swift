import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Upper-storey additions keep the arcade and the original ground-floor glass clear.
  mutating func marketCraft(_ x: Float, _ index: Int) {
    let bays = RegionalAtlas.CoastMarket.bays
    guard bays.indices.contains(index), x == bays[index] else { return }
    let z = RegionalAtlas.CoastMarket.front
    let origin = V3(x, RegionalAtlas.surface([x,z]), z)
    let roof = Float(index % 3)*0.55 + 6.8
    let side: Float = index.isMultiple(of: 2) ? -1 : 1
    let stone = V3(0.68,0.56,0.39), iron = V3(0.052,0.067,0.064)
    let timber = V3(0.28,0.112,0.043)
    func part(_ center: V3, _ size: V3, _ finish: Finish, _ color: V3) {
      box(origin + center, size, finish, color)
    }

    // Deep monsoon hoods on paired brackets. The drip strip sits below the lip.
    for j in -1...1 {
      let u = Float(j)*3.05
      let depth: Float = (index+j).isMultiple(of: 2) ? 0.83 : 0.62
      part([u,6.29,depth/2-0.21],[2.68,0.14,depth],.castConcrete,stone)
      part([u,6.19,depth-0.26],[2.66,0.065,0.055],.metal,iron)
      for hand: Float in [-1,1] {
        part([u+hand*1.22,6.075,0.02],[0.12,0.31,0.46],.wood,timber)
      }
    }
    // One projecting wash balcony, with inset rails and a contrasting timber cap.
    let balcony = Float((index+1)%3-1)*3.05
    part([balcony,4.16,0.49],[2.72,0.16,1.38],.castConcrete,stone*0.79)
    for hand: Float in [-1,1] {
      part([balcony+hand*1.03,4.015,0.38],[0.17,0.15,1.15],.castConcrete,stone)
      part([balcony+hand*1.29,5.07,0.63],[0.065,0.065,0.94],.wood,timber)
      for j in 0..<4 {
        part([balcony+hand*1.29,4.65,0.19+Float(j)*0.23],[0.035,0.83,0.035],.metal,iron)
      }
    }
    for j in -7...7 {
      let u = balcony+Float(j)*0.184
      part([u,4.65,1.11],[0.031,0.84,0.031],.metal,iron)
      if j.isMultiple(of: 2) {
        part([u,4.87,1.11],[0.065,0.092,0.065],.painted,stone)
      }
    }
    part([balcony,5.07,1.11],[2.69,0.074,0.082],.wood,timber)
    part([balcony,4.36,1.11],[2.62,0.04,0.049],.metal,iron)

    // Blade signs hang beyond the striped valance from the existing end posts.
    let post = side*4.67
    part([post,4.46,1.47],[0.086,0.12,3.23],.metal,iron)
    part([post,4.46,3.11],[0.12,0.16,0.09],.painted,stone)
    for hook: Float in [2.25,2.94] {
      part([post,4.21,hook],[0.035,0.42,0.035],.metal,iron)
    }
    marketTradeSign(origin+[post,3.49,2.595],index)

    // Rooftop plinths carry either a ribbed cistern or a bank of louvred condensers.
    let service = -side*2.74
    part([service,roof+0.21,-1.84],[2.65,0.22,2.12],.castConcrete,stone*0.76)
    if index % 3 == 1 {
      for hand: Float in [-1,1] {
        let u = service+hand*0.63
        part([u,roof+0.87,-1.84],[1.17,1.12,1.28],.painted,stone)
        part([u,roof+0.87,-1.18],[1.03,0.90,0.05],.metal,iron)
        for k in 0..<9 {
          part([u,roof+0.49+Float(k)*0.098,-1.138],[1.0,0.035,0.063],.metal,stone*0.77)
        }
      }
    } else {
      marketCistern(origin+[service,roof+0.32,-1.84],index)
    }
  }

  private mutating func marketCistern(_ base: V3, _ index: Int) {
    let tint = index.isMultiple(of: 2) ? V3(0.054,0.071,0.075) : V3(0.19,0.32,0.33)
    // Radius and height in metres. The first course seats into the support slab.
    let profile: [SIMD2<Float>] = [
      [0.78,-0.01],[0.85,0.09],[0.85,0.32],[0.89,0.36],[0.89,0.44],[0.85,0.48],
      [0.85,1.03],[0.89,1.07],[0.89,1.15],[0.85,1.19],[0.85,1.43],[0.70,1.58],
      [0.35,1.63],[0.35,1.74]
    ]
    for j in 0..<16 {
      func point(_ k: Int, _ ring: SIMD2<Float>) -> V3 {
        let angle = Float(k%16)*Float.pi/8
        return base+V3(cos(angle)*ring.x,ring.y,sin(angle)*ring.x)
      }
      for (lower,upper) in zip(profile,profile.dropFirst()) {
        quad(point(j,lower),point(j,upper),point(j+1,upper),point(j+1,lower),.painted,tint)
      }
      let lid = profile[profile.count-1]
      let center = base+V3(0,lid.y,0)
      for p in [center,point(j+1,lid),point(j,lid)] {
        batches[.painted,default:[]].append(QuarterVertex(p,[0,1,0],[p.x,p.z],tint))
      }
    }
  }

  private mutating func marketTradeSign(_ center: V3, _ index: Int) {
    // Nine-column enamel stencils for the eight fascia names in promenade order.
    let trades: [(V3,[Int])] = [
      ([0.025,0.21,0.16],[72,36,72,0,510,261,262,252,510]), // tea cup
      ([0.55,0.13,0.035],[16,84,186,84,16,511,254,124,56]), // rice bowl
      ([0.29,0.063,0.2],[124,68,124,68,124,68,124,68,124]), // silk spool
      ([0.045,0.12,0.25],[0,198,313,273,273,273,273,313,198]), // open book
      ([0.04,0.28,0.38],[16,146,84,56,511,56,84,146,16]), // ice crystal
      ([0.46,0.16,0.09],[16,0,16,124,108,254,130,254,511]), // cake
      ([0.06,0.23,0.12],[40,68,130,511,341,341,170,254,0]), // basket
      ([0.35,0.086,0.035],[16,56,124,146,273,273,130,124,254]) // tea pot
    ]
    let (paint,rows) = trades[index]
    let cream = V3(0.96,0.79,0.47)
    box(center,[0.091,1.1,1.1],.painted,cream)
    box(center,[0.107,1.02,1.02],.painted,paint)
    // One outward-facing strip per run of enamel on either side.
    for (row,bits) in rows.enumerated() {
      var col = 0
      while col < 9 {
        let start = col
        while col < 9 && bits & (256 >> col) != 0 { col += 1 }
        if col == start { col += 1; continue }
        for hand: Float in [-1,1] {
          let a = center+V3(hand*0.062,(4.5-Float(row))*0.094,hand*(4.5-Float(start))*0.094)
          let b = a+V3(0,-0.094,0)
          let span = V3(0,0,-hand*Float(col-start)*0.094)
          quad(a,b,b+span,a+span,.painted,cream)
        }
      }
    }
  }
}
