import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// The footprint of each fitting is shared with player and resident collision.
  mutating func sangamShopFittings(_ shop: RegionalShops.Shop) {
    let floor = shop.floorY
    let counter = shop.furniture[0]
    let c = (counter.lower + counter.upper) / 2
    let counterSize = counter.upper - counter.lower
    let timber: V3 = [0.33,0.21,0.13]
    let trim: V3 = [0.47,0.30,0.17]

    // A solid plinth, framed panels and narrow stone worktop read from both sides.
    box([c.x,floor+0.44,c.y],[counterSize.x,0.88,counterSize.y],.wood,timber)
    box([c.x,floor+0.055,c.y],[counterSize.x,0.11,counterSize.y],.wood,[0.24,0.16,0.11])
    box([c.x,floor+0.90,c.y],[counterSize.x,0.065,counterSize.y],.castConcrete,[0.53,0.49,0.41])
    for side: Float in [-1,1] {
      let x = c.x + side * (counterSize.x/2-0.012)
      box([x,floor+0.48,c.y],[0.024,0.58,counterSize.y-0.18],.wood,trim)
      for z: Float in [-0.27,0.27] {
        box([x+side*0.008,floor+0.48,c.y+z],[0.006,0.43,0.40],.wood,[0.36,0.23,0.14])
      }
    }

    // A compact tabletop scale leaves the customer-facing centre of the counter clear.
    let scaleZ = c.y - 0.42
    box([c.x,floor+0.965,scaleZ],[0.29,0.065,0.25],.metal,[0.28,0.31,0.29])
    box([c.x,floor+1.045,scaleZ],[0.19,0.11,0.17],.painted,[0.33,0.42,0.37])
    box([c.x-0.100,floor+1.055,scaleZ],[0.008,0.070,0.11],.painted,[0.86,0.79,0.61])
    box([c.x-0.105,floor+1.055,scaleZ],[0.005,0.045,0.006],.painted,[0.25,0.22,0.18])
    box([c.x,floor+1.115,scaleZ],[0.28,0.025,0.25],.metal,[0.62,0.59,0.50])

    let shelf = shop.furniture[1]
    let s = (shelf.lower+shelf.upper)/2
    let span = shelf.upper-shelf.lower
    let shelfBrown: V3 = [0.34,0.22,0.13]
    box([s.x,floor+0.15,s.y],[span.x,0.30,span.y],.wood,[0.26,0.17,0.11])
    box([s.x+span.x/2-0.025,floor+1.18,s.y],[0.05,1.78,span.y],.wood,[0.30,0.20,0.13])
    for side: Float in [-1,1] {
      box([s.x,floor+1.18,s.y+side*(span.y/2-0.035)],
          [span.x,1.78,0.07],.wood,shelfBrown)
    }

    // Labels face the aisle. Contents are grouped into short runs with distinct
    // heights and silhouettes so the display reads as a working provisions shop.
    let palette: [V3] = [[0.65,0.26,0.16],[0.70,0.56,0.29],[0.26,0.43,0.31],
                         [0.63,0.40,0.20],[0.36,0.35,0.48],[0.68,0.65,0.53]]
    let paper: V3 = [0.82,0.76,0.61]
    for level in 0..<4 {
      let boardY = floor+0.39+Float(level)*0.43
      box([s.x,boardY,s.y],[span.x,0.055,span.y],.wood,shelfBrown)
      // A lighter lip and metal price strips show the shelf depth from the aisle.
      box([shelf.lower.x+0.012,boardY-0.012,s.y],[0.024,0.055,span.y-0.12],
          .wood,[0.48,0.32,0.19])
      for group in 0..<7 {
        let z = s.y - 1.65 + Float(group)*0.55
        let color = palette[(group + level*2) % palette.count]
        let base = boardY + 0.028
        switch (group+level)%3 {
        case 0:
          // Low tins with a metallic rim and contrasting paper wrap.
          for offset: Float in [-0.115,0.115] {
            let zc = z+offset
            box([s.x,base+0.11,zc],[0.21,0.22,0.20],.painted,color)
            box([shelf.lower.x+0.194,base+0.115,zc],[0.008,0.085,0.14],.painted,paper)
            box([s.x,base+0.225,zc],[0.22,0.012,0.21],.metal,[0.53,0.49,0.40])
          }
        case 1:
          // Folded dry-goods packets with a top seam and a small front label.
          for offset: Float in [-0.11,0.11] {
            let zc = z+offset
            box([s.x,base+0.145,zc],[0.18,0.29,0.19],.painted,color)
            box([shelf.lower.x+0.210,base+0.30,zc],[0.17,0.018,0.17],.painted,color*0.82)
            box([shelf.lower.x+0.205,base+0.17,zc],[0.007,0.11,0.13],.painted,paper)
          }
        default:
          // Faceted jars and their capped tops catch light on different sides.
          for offset: Float in [-0.11,0.11] {
            let center = V3(s.x,base,z+offset)
            let radius: Float = 0.085, height: Float = 0.25
            for facet in 0..<8 {
              let a = Float(facet)*(.pi/4), b = Float(facet+1)*(.pi/4)
              let u = V3(cos(a)*radius,0,sin(a)*radius)
              let v = V3(cos(b)*radius,0,sin(b)*radius)
              quad(center+u,center+u+[0,height,0],center+v+[0,height,0],center+v,.painted,color)
            }
            box(center+[0,height+0.009,0],[0.15,0.018,0.15],.metal,[0.48,0.43,0.32])
            box([s.x-radius-0.004,base+0.13,z+offset],[0.006,0.09,0.115],.painted,paper)
          }
        }
        // Small unbranded shelf ticket, kept within the furnishing footprint.
        box([shelf.lower.x+0.004,boardY-0.004,z],[0.008,0.03,0.12],.painted,paper)
      }
    }
  }
}
