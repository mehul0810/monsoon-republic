import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Hardware for one existing canopy, in metres relative to its shop door.
  /// Nothing below head height or across the gap to the next bay.
  mutating func regionalArcadeCraft(_ origin: V3, index: Int, roof: Float) {
    typealias Market = RegionalAtlas.CoastMarket
    guard RegionalAtlas.landscape, Market.showcase, Market.bays.indices.contains(index),
          origin.x == Market.bays[index], origin.z == Market.front,
          abs(origin.y-RegionalAtlas.surface([origin.x,origin.z])) < 0.001,
          abs(roof-(6.8+Float(index%3)*0.55)) < 0.001 else { return }

    let iron = V3(0.051,0.064,0.061)
    let finishes: [V3] = [[0.136,0.246,0.197],[0.355,0.203,0.094],
                          [0.304,0.349,0.363],[0.181,0.225,0.216]]
    let pipe = finishes[index%finishes.count]
    let zinc = V3(0.455,0.418,0.326)
    let side: Float = index.isMultiple(of:2) ? 1 : -1

    // A roof hopper drains down the pier opposite the projecting trade sign.
    // The offset enters the masonry above the display, outside the cloth edge.
    let riser = origin + V3(side*4.867,0,0.099)
    let radius: Float = index%3 == 1 ? 0.052 : 0.061
    box(riser+[0,roof-0.071,-0.035],[0.16,0.302,0.315],.metal,pipe*0.79)
    let turn: Float = 2.67 + Float(index%3)*0.055
    func ring(_ i: Int, _ j: Int) -> V3 {
      let angle = Float(i%6) * (.pi/3)
      let x = radius*cos(angle), z = radius*sin(angle)
      switch j {
      case 0: return riser+[x,roof-0.19,z]
      case 1: return riser+[x,turn,z]
      case 2: return riser+[x,turn-0.113-z*0.707,-0.051+z*0.707]
      default: return riser+[x,turn-0.113-z,-0.185]
      }
    }
    for i in 0..<6 {
      for j in 0..<3 {
        quad(ring(i,j),ring(i+1,j),ring(i+1,j+1),ring(i,j+1),.metal,pipe)
      }
    }
    // Strap saddles extend through the recessed wall face at -0.2 m.
    for y in [turn+0.75,roof-1.03] {
      box(riser+[0,y,-0.119],[0.153,0.054,0.399],.metal,zinc)
    }

    // Three visible faces of folded channel. The fourth is the open side.
    // The lower arm clears the fascia, and the stay bears on the end post.
    func angleIron(_ a: V3, _ b: V3, _ r: Float, _ color: V3) {
      let x = V3(r,0,0), n = simd_normalize(simd_cross(b-a,V3(1,0,0)))*r
      quad(a-x-n,a+x-n,b+x-n,b-x-n,.metal,color)
      quad(a-x+n,a-x-n,b-x-n,b-x+n,.metal,color*0.84)
      quad(a+x-n,a+x+n,b+x+n,b+x-n,.metal,color*0.84)
    }
    for hand: Float in [-1,1] {
      let post = origin + V3(hand*4.665,0,0)
      let pivot = post+[0,2.596,0]
      let toe = post+[0,2.68,1.893]
      let rib = post+[0,3.153,0]
      let brace = pivot+(toe-pivot)*(0.39+0.075*Float((index+1)%3))
      angleIron(pivot,toe,0.038,iron)
      angleIron(rib,toe,0.032,pipe)
      angleIron(rib,brace,0.021,zinc)
      // Folded mounting plate and a brass key behind the pivot.
      let bracket = pivot+[0,0.064,0.006]
      let dx = V3(0.101,0,0), dy = V3(0,0.139,0)
      quad(bracket-dx-dy,bracket+dx-dy,bracket+dx+dy,bracket-dx+dy,.painted,pipe*0.68)
      let key = bracket+[0,0.044,0.005]
      quad(key-dx*0.3,key-dy*0.21,key+dx*0.3,key+dy*0.21,.metal,[0.64,0.366,0.087])
    }

    // A short insulated feed hangs from the actual pendant stems. Crossed
    // strips retain the cable profile along the promenade and from the kerb.
    let sag = 0.203 + Float((index*5)%8)*0.017
    func cable(_ step: Int) -> V3 {
      let t = Float(step)*0.25-1
      return origin + V3(t*3.82,2.91-sag*(1-t*t),0.8)
    }
    let dy = V3(0,0.012,0), dz = V3(0,0,0.012)
    for i in 0..<8 {
      let a = cable(i), b = cable(i+1)
      quad(a-dy,b-dy,b+dy,a+dy,.painted,iron*0.53)
      quad(a-dz,b-dz,b+dz,a+dz,.painted,iron*0.53)
    }
  }
}
