import AegisCore
import MonsoonWorld
import simd

/// Original, bounded home geometry. Walk-blocking objects use the corresponding
/// KavyaBungalow bounds, keeping rendered edges and collision in agreement.
extension QuarterStreetscape {
  static func bungalow() -> QuarterStreetscape {
    var s = QuarterStreetscape()
    // Contemporary palette: warm mineral walls, restrained dark metal,
    // natural oak joinery and pale stone. Colors are linear RGB.
    let plaster: V3 = [0.78,0.77,0.72], trim: V3 = [0.10,0.115,0.115]
    let pale: V3 = [0.82,0.82,0.79], wood: V3 = [0.43,0.31,0.21]
    let stone: V3 = [0.50,0.51,0.49]
    func solid(_ b: Bounds, _ low: Float, _ high: Float, _ material: Finish, _ tint: V3) {
      s.wall(b,low,high,material,tint)
    }
    func furnish(_ b: Bounds, _ low: Float, _ high: Float, _ material: Finish, _ tint: V3) {
      solid(b,low,high,material,tint)
    }
    // Low polygon oval rims add a recognizable ceramic edge without extending
    // either fixture beyond its walking footprint.
    func ovalRim(_ center: V3, _ outer: SIMD2<Float>, _ inner: SIMD2<Float>, _ color: V3) {
      for index in 0..<24 {
        let a = Float(index) * 2 * .pi / 24
        let b = Float(index + 1) * 2 * .pi / 24
        let oa = center + V3(cos(a) * outer.x, 0, sin(a) * outer.y)
        let ob = center + V3(cos(b) * outer.x, 0, sin(b) * outer.y)
        let ia = center + V3(cos(a) * inner.x, 0, sin(a) * inner.y)
        let ib = center + V3(cos(b) * inner.x, 0, sin(b) * inner.y)
        s.quad(oa,ia,ib,ob,.bungalowCeramic,color)
      }
    }
    func ceramicBowl(_ center: V3, _ outer: SIMD2<Float>, _ inner: SIMD2<Float>,
                     _ baseHeight: Float, _ color: V3) {
      ovalRim(center, outer, inner, color)
      for index in 0..<24 {
        let a = Float(index) * 2 * .pi / 24
        let b = Float(index + 1) * 2 * .pi / 24
        func point(_ angle: Float, _ radius: SIMD2<Float>, _ height: Float) -> V3 {
          V3(center.x + cos(angle) * radius.x, height, center.z + sin(angle) * radius.y)
        }
        let lowerOuter = outer * 0.68
        let lowerInner = inner * 0.56
        s.quad(point(a,outer,center.y),point(b,outer,center.y),
               point(b,lowerOuter,baseHeight),point(a,lowerOuter,baseHeight),.bungalowCeramic,color)
        s.quad(point(b,inner,center.y),point(a,inner,center.y),
               point(a,lowerInner,baseHeight + 0.035),point(b,lowerInner,baseHeight + 0.035),
               .bungalowCeramic,color * 0.79)
      }
    }
    // Street edge, pavement, front garden, path and the sheltered rear terrace.
    solid(KavyaBungalow.plot,-0.14,0.025,.painted,[0.29,0.39,0.22])
    s.box([50,0.037,-20.0],[30,0.025,4],.asphalt,[0.115,0.12,0.12])
    s.box([50,0.052,-17.75],[30,0.055,0.5],.cement,stone)
    for x: Float in [39,45,51,57,63] {
      s.box([x,0.054,-20.1],[2.2,0.01,0.12],.marking,[0.68,0.65,0.48])
    }
    // Broad, flush architectural path with narrow expansion joints.
    s.box([50,0.050,-12.85],[2.2,0.06,9.7],.cement,[0.64,0.63,0.59])
    for z in stride(from: Float(-17), through: Float(-8.5), by: 0.72) {
      s.box([50,0.084,z],[2.05,0.008,0.022],.painted,[0.35,0.34,0.30])
    }
    // A level rear terrace meets the house; the pool sits inside its surface.
    s.box([50,0.048,13.2],[21,0.04,10.8],.cement,[0.64,0.63,0.59])
    for x in stride(from: Float(40), through: Float(60), by: 1.0) {
      s.box([x,0.071,9.0],[0.012,0.004,2.1],.painted,[0.39,0.37,0.33])
    }
    // Keep the full 2D wall colliders while cutting visual window openings in
    // the front walls. The other wall and door geometry stays unchanged.
    let windowCenters: [Float] = [44.5,55.5]
    let windowHalf: Float = 2.31
    let sill: Float = 0.71, head: Float = 2.65
    for (index, b) in KavyaBungalow.walls.enumerated() {
      if b.lower.x == 41 && b.upper.x == 41.2 && b.lower.y < 1.45 && b.upper.y > 6.55 {
        s.bedroomWindow(in: b)
        continue
      }
      guard index < windowCenters.count else {
        solid(b,0.04,3.0,.plaster,plaster)
        continue
      }
      let center = windowCenters[index]
      let left = center - windowHalf, right = center + windowHalf
      solid(Bounds(b.lower,[left,b.upper.y]),0.04,3.0,.plaster,plaster)
      solid(Bounds([right,b.lower.y],b.upper),0.04,3.0,.plaster,plaster)
      let opening = Bounds([left,b.lower.y],[right,b.upper.y])
      solid(opening,0.04,sill,.plaster,plaster)
      solid(opening,head,3.0,.plaster,plaster)
      // No culling is enabled in the game pass: this one pane is visible from
      // both sides and avoids blending two coincident transparent surfaces.
      s.quad([left,sill,-7.9],[right,sill,-7.9],[right,head,-7.9],
             [left,head,-7.9],.displayGlass,[0.78,0.85,0.84])
    }
    // Living-room side exit keeps the backyard reachable around the house
    // while the rear suite vestibule remains private. Its hinged leaf uses
    // the same interaction and collision system as the room doors.
    solid(Bounds([41,-3],[41.2,-1]),2.35,3.0,.plaster,plaster)
    s.box([41.1,2.39,-2],[0.26,0.10,2.0],.wood,trim)
    for z: Float in [-3,-1] { s.box([41.1,1.22,z],[0.26,2.36,0.08],.wood,trim) }
    for opening in [KavyaBungalow.frontDoor,KavyaBungalow.backDoor] {
      solid(opening,2.35,3.0,.plaster,plaster)
    }
    // Bedroom and bathroom share a private vestibule beyond the hall wall.
    // The bedroom opening is an arch, and the bathroom has a hinged door.
    for opening: (Float, Float, Float) in [(48.8,-4.4,2.0),(51.2,-4.4,2.0),
                                           (48.8,3.0,2.0),(48.8,6.35,1.9),
                                           (51.2,6.35,1.9)] {
      let (x,z,width) = opening
      s.box([x,2.68,z],[0.20,0.64,width],.plaster,plaster)
      for edge: Float in [-1,1] {
        s.box([x,1.22,z+edge*(width/2-0.02)],[0.26,2.36,0.08],.wood,trim)
      }
    }
    s.box([50,0.04,0],[18,0.04,16],.shopFloor,[0.71,0.70,0.66])
    // A distinct timber finish softens the living and sleeping rooms. The
    // flush overlays do not alter the walkable floor or any door collider.
    for z: (Float, Float) in [(-7.8,-0.1),(0.1,7.8)] {
      s.quad([41.2,0.061,z.0],[41.2,0.061,z.1],
             [48.7,0.061,z.1],[48.7,0.061,z.0],.bungalowOak,[0.57,0.39,0.24])
    }
    s.box([50,3.08,0],[18.5,0.16,16.5],.cement,[0.52,0.48,0.40])
    // Low, flat roof and a shallow parapet establish a modern profile. The
    // existing solid ceiling remains the weather and camera boundary.
    let fascia: V3 = [0.11,0.12,0.12]
    s.box([50,3.22,0],[18.65,0.18,16.65],.painted,fascia)
    s.box([50,3.34,0],[18.20,0.06,16.20],.cement,[0.64,0.64,0.61])
    s.box([50,3.39,-8.16],[18.3,0.10,0.12],.painted,fascia)
    s.box([50,3.39,8.16],[18.3,0.10,0.12],.painted,fascia)
    for x: Float in [40.88,59.12] {
      s.box([x,3.39,0],[0.12,0.10,16.3],.painted,fascia)
    }
    for z: Float in [-8.12,8.12] {
      s.box([50,2.5,z],[2.24,0.10,0.17],.wood,trim)
      for x: Float in [48.96,51.04] { s.box([x,1.22,z],[0.09,2.4,0.17],.wood,trim) }
    }
    // Dark aluminium surrounds and mullions span the actual cut openings;
    // their depth covers the full masonry reveal from both sides.
    for x in windowCenters {
      for dx: Float in [-2.31,2.31] {
        s.box([x+dx,1.68,-7.9],[0.08,2.02,0.24],.metal,trim)
      }
      for y: Float in [0.71,2.65] {
        s.box([x,y,-7.9],[4.70,0.08,0.24],.metal,trim)
      }
      for dx: Float in [-0.77,0.77] {
        s.box([x+dx,1.68,-7.9],[0.045,1.94,0.10],.metal,trim)
      }
    }
    // Slender timber feature fins give the large panels depth. They remain
    // flush to the existing exterior wall and do not protrude into walkways.
    for x: Float in [41.40,41.62,41.84,58.16,58.38,58.60] {
      s.box([x,1.48,-8.115],[0.09,2.74,0.07],.wood,wood)
    }
    let veranda = KavyaBungalow.verandaRoof
    let verandaCenter = (veranda.lower + veranda.upper) / 2
    let verandaSize = veranda.upper - veranda.lower
    s.box([verandaCenter.x,KavyaBungalow.verandaRoofTop-0.09,verandaCenter.y],
          [verandaSize.x,0.18,verandaSize.y],.painted,trim)
    s.box([50,2.64,-9.03],[11.2,0.08,1.9],.wood,[0.40,0.29,0.20])
    // Recessed narrow warm lighting sits within the underside of the canopy.
    for x: Float in [46.6,50,53.4] {
      s.box([x,2.59,-9.03],[0.60,0.025,0.07],.lampDiffuser,[0.90,0.78,0.62])
    }
    for column in KavyaBungalow.verandaColumns {
      let center = (column.lower + column.upper) / 2
      let size = column.upper - column.lower
      s.box([center.x,1.39,center.y],[0.17,2.70,0.17],.metal,trim)
      s.box([center.x,0.16,center.y],[size.x,0.24,size.y],.cement,[0.50,0.50,0.47])
    }
    // Ceiling lights and framed pieces are above the walkable path.
    for x: Float in [44.7,50,55.3] { for z: Float in [-4,4] {
      if x == 44.7 && z == 4 {
        for px: Float in [42.30,46.54] {
          s.box([px,2.984,5.20],[0.10,0.018,0.10],.bungalowLamp,[0.98,0.80,0.59])
        }
        continue
      }
      s.box([x,2.97,z],[0.55,0.06,0.30],x == 50 ? .lampDiffuser : .bungalowLamp,[0.96,0.88,0.72])
    }}
    for fixture in BungalowActivities.Fixture.allCases where fixture.lightIndex != nil {
      let p = fixture.point
      let offset: Float = p.x < 50 ? -0.009 : 0.009
      s.box([p.x,1.29,p.y],[0.032,0.104,0.074],.painted,[0.81,0.79,0.74])
      s.box([p.x+offset,1.29,p.y],[0.030,0.046,0.040],.bungalowCeramic,[0.92,0.89,0.82])
    }
    // A framed abstract print on the living side wall stays clear of the
    // circulation zone. It is original geometric decoration, not imported art.
    s.box([41.23,1.76,-4.8],[0.045,0.90,1.45],.metal,trim)
    s.box([41.26,1.76,-4.8],[0.025,0.80,1.35],.painted,[0.57,0.61,0.56])
    s.box([41.28,1.70,-4.8],[0.018,0.16,1.25],.painted,[0.31,0.36,0.33])
    s.bungalowLivingFurniture()
    s.bungalowRoundedBox([47.9,0.338,-1.0],[1.095,0.49,0.36],radius:0.028,finish:.wood,color:[0.34,0.22,0.14])
    for x: Float in [47.65,48.15] {
      s.bungalowRoundedBox([x,0.348,-1.181],[0.49,0.42,0.015],radius:0.006,finish:.wood,color:[0.41,0.28,0.17])
    }
    s.bungalowRoundedBox([47.9,0.63,-1.0],[1.10,0.06,0.42],radius:0.015,finish:.bungalowStone,color:[0.66,0.62,0.55])
    // An off panel sits behind the separate powered screen.
    s.box([47.9,1.33,-0.76],[1.95,1.10,0.07],.metal,trim)
    s.box([47.9,1.33,-0.799],[1.86,1.01,0.006],.window,[0.041,0.054,0.057])
    for x: Float in [47.55,48.25] {
      s.box([x,0.716,-0.773],[0.035,0.12,0.034],.metal,trim)
      s.box([x,0.665,-0.866],[0.16,0.012,0.22],.metal,trim)
    }
    s.bungalowKitchenFurniture()
    s.bungalowBed()
    s.quad([41.2,2.998,0.1],[48.7,2.998,0.1],[48.7,2.998,7.8],[41.2,2.998,7.8],
           .plaster,[0.79,0.75,0.66])
    s.bedroomGarden()
    s.bungalowWardrobe()
    // Warm stone tile and fine recessed-looking joints bring the en-suite
    // palette together. The shower tray stays above the surrounding floor.
    let limestone: V3 = [0.69,0.63,0.53]
    let grout: V3 = [0.48,0.44,0.38]
    let brass: V3 = [0.65,0.50,0.29]
    s.quad([51.32,0.061,0.11],[51.32,0.061,7.79],
           [58.79,0.061,7.79],[58.79,0.061,0.11],.bungalowStone,limestone)
    for x in stride(from: Float(51.9), through: Float(58.5), by: 0.6) {
      let sections: [(Float, Float)] = x > 57.5 ? [(0.11,3.60),(5.39,7.79)] : [(0.11,7.79)]
      for (start,end) in sections {
        s.box([x,0.063,(start+end)/2],[0.009,0.002,end-start],.painted,grout)
      }
    }
    for z in stride(from: Float(0.7), through: Float(7.7), by: 0.6) {
      let end: Float = (3.60...5.39).contains(z) ? 57.5 : 58.79
      s.box([(51.32+end)/2,0.063,z],[end-51.32,0.002,0.009],.painted,grout)
    }
    s.box([55.05,1.40,7.786],[7.48,2.72,0.018],.bungalowStone,limestone)
    s.box([58.786,1.40,3.95],[0.018,2.72,7.68],.bungalowStone,limestone)
    for y: Float in [0.66,1.31,1.96,2.61] {
      s.box([55.05,y,7.775],[7.48,0.008,0.004],.painted,grout)
      s.box([58.775,y,3.95],[0.004,0.008,7.68],.painted,grout)
    }
    for x in stride(from: Float(51.9), through: Float(58.5), by: 0.6) {
      s.box([x,1.40,7.775],[0.008,2.72,0.004],.painted,grout)
    }
    for z in stride(from: Float(0.7), through: Float(7.7), by: 0.6) {
      s.box([58.775,1.40,z],[0.004,2.72,0.008],.painted,grout)
    }
    // Bathroom: distinct toilet, seat, cistern, basin and wall-mounted taps.
    s.bungalowRoundedBox([57.18,0.17,6.52],[0.41,0.26,0.43],radius:0.09,finish:.bungalowCeramic,color:pale)
    s.bungalowRoundedBox([57.18,0.33,6.72],[0.39,0.24,0.44],radius:0.108,finish:.bungalowCeramic,color:pale)
    ceramicBowl([57.18,0.49,6.30],[0.34,0.425],[0.20,0.265],0.28,[0.91,0.91,0.88])
    s.bungalowRoundedBox([57.18,0.744,7.011],[0.55,0.65,0.334],radius:0.056,
                         finish:.bungalowCeramic,color:[0.92,0.91,0.86])
    s.bungalowRoundedBox([57.18,1.071,7.011],[0.552,0.035,0.336],radius:0.015,
                         finish:.bungalowCeramic,color:[0.94,0.93,0.89])
    s.bungalowRoundedBox([57.18,1.091,7.02],[0.062,0.012,0.036],radius:0.005,
                         finish:.metal,color:[0.63,0.63,0.60])
    s.bungalowRoundedBox([53.65,0.49,7.35],[1.24,0.51,0.67],radius:0.027,
                         finish:.wood,color:[0.38,0.27,0.18])
    for y: Float in [0.37,0.60] {
      s.bungalowRoundedBox([53.65,y,7.012],[1.22,0.218,0.023],radius:0.009,
                           finish:.wood,color:[0.44,0.31,0.20])
      s.box([53.65,y+0.066,7.001],[0.30,0.012,0.009],.metal,trim)
    }
    // Join the rectangular counter to the oval bowl without gaps at the corners.
    let rimColor: V3 = [0.95,0.95,0.92]
    let sinkCenter: V3 = [53.65,0.89,7.20]
    for segment in 0..<24 {
      func points(_ angle: Float) -> (V3,V3) {
        let dir = SIMD2(cos(angle),sin(angle))
        let oval = dir * SIMD2<Float>(0.45,0.23)
        let edge = dir / max(abs(dir.x),abs(dir.y)) * SIMD2<Float>(0.58,0.25)
        return (sinkCenter + V3(oval.x,0,oval.y), sinkCenter + V3(edge.x,0,edge.y))
      }
      let (a,b) = points(Float(segment) * .pi / 12)
      let (c,d) = points(Float(segment+1) * .pi / 12)
      s.quad(b,a,c,d,.bungalowCeramic,rimColor)
      s.quad(d,d - [0,0.13,0],b - [0,0.13,0],b,.bungalowCeramic,rimColor)
    }
    s.box([53.65,0.825,7.56],[1.16,0.13,0.22],.bungalowCeramic,rimColor)
    s.bungalowRoundedBox([53.65,1.08,7.52],[0.065,0.28,0.065],radius:0.022,
                         finish:.metal,color:brass)
    s.bungalowRoundedBox([53.65,1.22,7.28],[0.055,0.055,0.48],radius:0.022,
                         finish:.metal,color:brass)
    ceramicBowl(sinkCenter,[0.45,0.23],[0.33,0.16],0.76,rimColor)
    // Close the entire ellipse at the bottom of the bowl. Slope the ceramic
    // gently from its seam down to the circular metal drain.
    let drain = V3(sinkCenter.x,0.783,sinkCenter.z)
    for index in 0..<24 {
      let a = Float(index)*2 * .pi/24, b = Float(index+1)*2 * .pi/24
      func bottom(_ angle: Float) -> V3 {
        [drain.x+0.33*0.56*cos(angle),0.795,drain.z+0.16*0.56*sin(angle)]
      }
      func lip(_ angle: Float) -> V3 { drain + V3(cos(angle)*0.022,0,sin(angle)*0.022) }
      s.quad(bottom(a),lip(a),lip(b),bottom(b),.bungalowCeramic,rimColor)
      for p in [drain,lip(b),lip(a)] {
        s.batches[.metal,default:[]].append(QuarterVertex(p,[0,1,0],[0,0],[0.31,0.30,0.27]))
      }
    }
    // Oval glass and concentric rings remain in front of the tile surface.
    // The softly lit outer ring is separate from the brushed brass trim.
    for segment in 0..<48 {
      let a = Float(segment+1) * 2 * .pi / 48
      let b = Float(segment) * 2 * .pi / 48
      func mirrorPoint(_ angle: Float, _ rx: Float, _ ry: Float, _ z: Float) -> V3 {
        [53.65 + cos(angle)*rx, 1.70 + sin(angle)*ry, z]
      }
      s.quad(mirrorPoint(a,0.53,0.65,7.760),mirrorPoint(b,0.53,0.65,7.760),
             mirrorPoint(b,0.50,0.62,7.760),mirrorPoint(a,0.50,0.62,7.760),
             .bungalowLamp,[0.91,0.78,0.57])
      s.quad(mirrorPoint(a,0.50,0.62,7.752),mirrorPoint(b,0.50,0.62,7.752),
             mirrorPoint(b,0.48,0.60,7.752),mirrorPoint(a,0.48,0.60,7.752),.metal,brass)
      s.quad([53.65,1.70,7.749],mirrorPoint(a,0.48,0.60,7.749),
             mirrorPoint(b,0.48,0.60,7.749),[53.65,1.70,7.749],.window,[0.36,0.40,0.39])
    }
    // A wall rail and two hanging towels stay within the wall clearance.
    s.box([55.45,1.90,7.68],[0.90,0.035,0.035],.metal,brass)
    for x: Float in [55.02,55.88] {
      s.box([x,1.90,7.73],[0.035,0.055,0.13],.metal,brass)
    }
    for centerX: Float in [55.22,55.65] {
      for strip in 0..<10 {
        func towelPoint(_ i: Int, _ y: Float) -> V3 {
          let x = centerX - 0.19 + Float(i) * 0.038
          return [x,y,7.655 + 0.009*sin(Float(i)*1.25)]
        }
        s.quad(towelPoint(strip,1.88),towelPoint(strip+1,1.88),
               towelPoint(strip+1,1.19),towelPoint(strip,1.19),.bungalowFabric,[0.82,0.79,0.72])
      }
    }
    s.bungalowRoundedBox([54.09,0.965,7.41],[0.091,0.15,0.079],radius:0.018,
                         finish:.bungalowCeramic,color:[0.41,0.47,0.42])
    s.box([54.09,1.05,7.385],[0.055,0.012,0.076],.metal,trim)
    // Wall-mounted shower fittings remain outside the circulation path.
    s.box([58.70,1.78,4.45],[0.04,1.30,0.04],.metal,brass)
    s.box([58.58,2.39,4.45],[0.26,0.05,0.05],.metal,brass)
    s.box([58.47,2.35,4.45],[0.22,0.06,0.30],.metal,brass)
    s.box([58.70,1.18,4.45],[0.06,0.12,0.12],.metal,brass)
    s.box([58.16,0.059,4.49],[1.25,0.006,1.76],.bungalowStone,[0.47,0.54,0.53])
    let screen = KavyaBungalow.showerScreen
    let screenZ = (screen.lower.y + screen.upper.y)*0.5
    s.quad([screen.upper.x,0.08,screenZ],[screen.lower.x,0.08,screenZ],
           [screen.lower.x,2.04,screenZ],[screen.upper.x,2.04,screenZ],.displayGlass,[0.84,0.91,0.89])
    s.box([57.61,1.06,screenZ],[0.022,2.0,0.026],.metal,[0.36,0.38,0.38])
    s.box([58.20,0.084,screenZ],[1.20,0.033,0.040],.metal,[0.33,0.35,0.35])
    s.box([58.49,0.064,4.45],[0.068,0.009,0.76],.metal,[0.26,0.28,0.29])
    for slot in 0..<10 {
      s.box([58.49,0.069,4.11+Float(slot)*0.073],[0.045,0.002,0.024],.painted,trim)
    }
    // Pool is a visible lined basin with water and coping. Walking is blocked
    // at its edge until swimming and water entry are implemented.
    let p = KavyaBungalow.pool
    // Reuse the game's time-varying water lighting for a bounded pool surface.
    // This is a rendered surface; the edge remains a walking barrier.
    solid(p,0.029,0.078,.harbourWater,[0.085,0.34,0.38])
    for edge in KavyaBungalow.poolEdge { solid(edge,0.035,0.12,.cement,[0.77,0.75,0.68]) }
    // Dark tile lip and fine, individually spaced coping joints frame the water.
    for z: Float in [11.15,16.85] {
      s.box([55.5,0.125,z],[6.65,0.015,0.065],.glazedTile,[0.20,0.43,0.46])
      for x in stride(from: Float(52.35), through: Float(58.65), by: 0.45) {
        s.box([x,0.128,z < 14 ? 10.99 : 17.01],[0.018,0.008,0.18],.painted,[0.53,0.54,0.50])
      }
    }
    for x: Float in [52.15,58.85] {
      s.box([x,0.125,14],[0.065,0.015,5.65],.glazedTile,[0.20,0.43,0.46])
      for z in stride(from: Float(11.4), through: Float(16.6), by: 0.45) {
        s.box([x < 55 ? 51.99 : 59.01,0.128,z],[0.18,0.008,0.018],.painted,[0.53,0.54,0.50])
      }
    }
    // Three pale shallow-entry treads appear at the near end of the basin.
    for (index,z): (Int,Float) in [11.52,12.04,12.56].enumerated() {
      s.box([52.77,0.083,z],[1.20-Float(index)*0.12,0.008,0.40],.painted,[0.43,0.65,0.65])
      s.box([52.77,0.088,z-0.19],[1.20-Float(index)*0.12,0.007,0.025],.painted,[0.64,0.76,0.73])
    }
    // Ladder stays inside the existing blocking edge, with no new walk collider.
    for z: Float in [14.25,14.95] {
      s.box([58.78,0.49,z],[0.055,0.74,0.055],.metal,[0.62,0.65,0.64])
      s.box([58.70,0.87,z],[0.20,0.055,0.055],.metal,[0.62,0.65,0.64])
    }
    for y: Float in [0.30,0.55] {
      s.box([58.78,y,14.60],[0.055,0.045,0.70],.metal,[0.62,0.65,0.64])
    }
    // Render and collide against the same game-owned planter footprints.
    for planter in KavyaBungalow.planters {
      let center = (planter.lower + planter.upper) / 2
      let x = center.x, z = center.y
      s.box([x,0.13,z],[0.64,0.22,0.64],.cement,[0.44,0.38,0.28])
      for offset: V3 in [[-0.16,0.44,0],[0.16,0.47,0.07],[0,0.65,-0.08]] {
        s.box(V3(x,0,z)+offset,[0.38,0.46,0.38],.painted,[0.17,0.29,0.12])
      }
    }
    return s
  }
}
