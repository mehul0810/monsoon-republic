import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  mutating func regionalShop(_ shop: RegionalShops.Shop, site: RegionalAtlas.Site) {
    let bounds = site.bounds, center = site.center, size = bounds.upper - bounds.lower
    let floor = shop.floorY, roof = floor + site.height
    var low = floor
    for x in stride(from: bounds.lower.x, through: bounds.upper.x, by: 2.5) {
      for z in stride(from: bounds.lower.y, through: bounds.upper.y, by: 2.5) {
        low = min(low, RegionalAtlas.meshGround([x,z]))
      }
    }
    let plaster: V3 = [0.68, 0.57, 0.40]
    for part in shop.interior.walls { wall(part, low - 1, roof, .limeRender, plaster) }
    wall(shop.interior.doorway, floor + 2.45, roof, .limeRender, plaster)
    wall(bounds, floor - 0.12, floor, .cement, [0.43, 0.365, 0.29])
    wall(bounds, floor + RegionalShops.ceilingHeight, floor + RegionalShops.ceilingHeight + 0.12,
         .limeRender, [0.72, 0.66, 0.54])
    box([center.x,roof + 0.12,center.y],[size.x+0.6,0.24,size.y+0.7],.metal,[0.36,0.36,0.31])
    addRoomFixture(at: shop.aisle)
    let ramp = shop.ramp
    for x in 0..<6 { for z in 0..<9 {
      func corner(_ a: Int, _ b: Int) -> V3 {
        let p = ramp.lower + (ramp.upper - ramp.lower) * SIMD2(Float(a) / 6, Float(b) / 9)
        return [p.x, (RegionalShops.floor(at: p) ?? RegionalAtlas.surface(p)) + 0.004, p.y]
      }
      quad(corner(x,z), corner(x,z+1), corner(x+1,z+1), corner(x+1,z), .cement, [0.43, 0.365, 0.29])
    }}
    let counter = shop.furniture[0]
    let p = (counter.lower + counter.upper) / 2, span = counter.upper - counter.lower
    box([p.x,floor+0.45,p.y],[span.x,0.9,span.y],.wood,[0.33,0.21,0.12])
    box([p.x,floor+0.93,p.y],[span.x+0.08,0.06,span.y+0.08],.wood,[0.50,0.33,0.20])
    // A compact weighing tray sits at one end, leaving the space between the
    // customer and seller open.
    let scaleZ = p.y - 0.43
    box([p.x,floor+0.99,scaleZ],[0.25,0.06,0.25],.metal,[0.32,0.33,0.29])
    box([p.x,floor+1.08,scaleZ],[0.09,0.14,0.09],.metal,[0.44,0.43,0.35])
    box([p.x,floor+1.17,scaleZ],[0.30,0.04,0.30],.metal,[0.63,0.59,0.47])
    // Shelf boards, supports and plinth stay within the shared collision area.
    let shelf = shop.furniture[1]
    let shelfCenter = (shelf.lower + shelf.upper) / 2, shelfSpan = shelf.upper - shelf.lower
    box([shelfCenter.x,floor+0.16,shelfCenter.y],[shelfSpan.x,0.32,shelfSpan.y],.wood,[0.30,0.19,0.11])
    for side: Float in [-1,1] {
      box([shelfCenter.x,floor+1.05,shelfCenter.y+side*(shelfSpan.y/2-0.045)],
          [shelfSpan.x,1.8,0.09],.wood,[0.31,0.20,0.12])
    }
    func jar(_ base: V3, _ radius: Float, _ height: Float, _ color: V3) {
      for side in 0..<8 {
        let a = Float(side) * .pi / 4, b = Float(side + 1) * .pi / 4
        let first = V3(cos(a)*radius,0,sin(a)*radius)
        let second = V3(cos(b)*radius,0,sin(b)*radius)
        quad(base+first,base+first+[0,height,0],base+second+[0,height,0],base+second,.painted,color)
      }
      box(base+[0,height+0.012,0],[radius*1.7,0.024,radius*1.7],.metal,[0.43,0.37,0.27])
    }
    let colors: [V3] = [[0.67,0.31,0.17], [0.72,0.61,0.37], [0.26,0.42,0.29],
                        [0.73,0.49,0.21], [0.38,0.37,0.52]]
    for level in 0..<3 {
      let boardY = floor+0.55+Float(level)*0.55
      box([shelfCenter.x,boardY,shelfCenter.y],
          [shelfSpan.x,0.08,shelfSpan.y],.wood,[0.37,0.25,0.15])
      for slot in -2...2 {
        let z = shelfCenter.y+Float(slot)*0.70
        let color = colors[(slot+2+level)%colors.count]
        if (slot+level).isMultiple(of: 2) {
          jar([shelfCenter.x,boardY+0.04,z],0.12,0.24,color)
          box([shelfCenter.x-0.12,boardY+0.17,z],[0.015,0.09,0.15],.painted,[0.84,0.76,0.55])
        } else {
          let height: Float = level == 1 ? 0.32 : 0.25
          box([shelfCenter.x,boardY+0.04+height/2,z],[0.24,height,0.30],.painted,color)
          box([shelfCenter.x-0.126,boardY+0.04+height*0.58,z],
              [0.012,0.10,0.22],.painted,[0.85,0.77,0.57])
        }
      }
    }
    box([bounds.lower.x-0.08,floor+2.85,center.y],[0.12,0.62,7.05],.painted,[0.16,0.29,0.23])
    letters("SANGAM PROVISIONS",x:bounds.lower.x-0.15,y:floor+2.85,z:center.y,side:-1,pitch:0.07)
  }
}
