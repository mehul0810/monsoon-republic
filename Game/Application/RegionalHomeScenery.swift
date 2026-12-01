import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  mutating func regionalHome(_ home: RegionalHomes.Home, site: RegionalAtlas.Site) {
    let bounds = site.bounds, center = site.center, size = bounds.upper - bounds.lower
    let stone: V3 = [0.54, 0.396, 0.28]
    addRoomFixture(at: home.aisle)
    let floor = home.floorY, roof = floor + site.height
    // Extend foundations below all boundary terrain. The terrain mesh is
    // clipped to this footprint by appendTerrain; cars retain its full bounds.
    var low = floor
    for x in stride(from: bounds.lower.x, through: bounds.upper.x, by: 2.5) {
      for z in stride(from: bounds.lower.y, through: bounds.upper.y, by: 2.5) {
        low = min(low, RegionalAtlas.meshGround([x,z]))
      }
    }
    for wallBounds in home.interior.walls { wall(wallBounds, low - 1, roof, .firedBrick, stone) }
    wall(home.interior.doorway, floor + RegionalHomes.doorwayHeight, roof, .firedBrick, stone)
    wall(bounds, floor - 0.12, floor, .cement, [0.43, 0.365, 0.29])
    // A continuous ground-floor ceiling provides a real sheltered room below
    // the existing taller courtyard/hut roof.
    wall(bounds, floor + RegionalHomes.ceilingHeight, floor + RegionalHomes.ceilingHeight + 0.12,
         .limeRender, [0.63, 0.56, 0.45])
    // A small conforming ramp grades the flat doorway onto the original
    // regional walking surface; the matching terrain footprint is clipped.
    let ramp = home.ramp
    for x in 0..<6 { for z in 0..<9 {
      func corner(_ a: Int, _ b: Int) -> V3 {
        let p = ramp.lower + (ramp.upper - ramp.lower) * SIMD2(Float(a) / 6, Float(b) / 9)
        return [p.x, (RegionalHomes.floor(at: p) ?? RegionalAtlas.surface(p)) + 0.004, p.y]
      }
      quad(corner(x,z), corner(x,z+1), corner(x+1,z+1), corner(x+1,z), .cement, [0.43, 0.365, 0.29])
    }}
    // Retain the authored +Z exterior window bands and roof silhouette.
    let levels = max(1, Int(site.height / 3.3))
    for level in 0..<levels {
      box([center.x,floor + Float(level)*3.2 + 1.84,bounds.upper.y + 0.02],
          [size.x*0.80,1.24,0.08],.window,[0.13,0.255,0.225])
    }
    box([center.x,roof + 0.12,center.y],[size.x+0.6,0.24,size.y+0.7],.metal,[0.36,0.36,0.31])
    // These details stay within the two matching collision footprints.
    for (i, item) in home.furniture.enumerated() {
      let p = (item.lower + item.upper) / 2, span = item.upper - item.lower
      if i == 0 {
        // Timber bed frame, mattress, pillow and a folded woven cover.
        box([p.x,floor+0.19,p.y],[span.x,0.38,span.y],.wood,[0.31,0.20,0.12])
        box([p.x,floor+0.43,p.y],[span.x-0.08,0.12,span.y-0.08],.painted,[0.69,0.60,0.45])
        let pillowX = p.x + (home.interior.facingNegativeX ? 0.50 : -0.50)
        box([pillowX,floor+0.53,p.y],[0.34,0.09,span.y*0.42],.painted,[0.78,0.72,0.60])
        box([p.x-(home.interior.facingNegativeX ? 0.36 : -0.36),floor+0.50,p.y],
            [0.40,0.04,span.y-0.12],.painted,[0.38,0.28,0.20])
      } else {
        // Low cupboard with a recessed pair of panels and metal pulls.
        box([p.x,floor+0.43,p.y],[span.x,0.86,span.y],.wood,[0.30,0.19,0.11])
        box([p.x,floor+0.88,p.y],[span.x+0.02,0.05,span.y+0.02],.wood,[0.41,0.27,0.16])
        for side: Float in [-1,1] {
          box([p.x,floor+0.45,p.y+side*span.y*0.23],
              [span.x+0.015,0.54,span.y*0.36],.wood,[0.35,0.23,0.14])
          box([p.x,floor+0.46,p.y+side*span.y*0.08],
              [span.x+0.025,0.13,0.045],.metal,[0.51,0.43,0.29])
        }
      }
    }
  }
}
