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
    for opening in [KavyaBungalow.frontDoor,KavyaBungalow.backDoor] {
      solid(opening,2.35,3.0,.plaster,plaster)
    }
    for x: Float in [48.8,51.2] { for z: Float in [-4.4,3.0] {
      s.box([x,2.68,z],[0.20,0.64,2.0],.plaster,plaster)
      for edge: Float in [-1,1] { s.box([x,1.22,z+edge*0.98],[0.26,2.36,0.08],.wood,trim) }
    }}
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
      s.box([x,2.97,z],[0.55,0.06,0.30],.lampDiffuser,[0.96,0.88,0.72])
    }}
    // A framed abstract print on the living side wall stays clear of the
    // circulation zone. It is original geometric decoration, not imported art.
    s.box([41.23,1.76,-4.8],[0.045,0.90,1.45],.metal,trim)
    s.box([41.26,1.76,-4.8],[0.025,0.80,1.35],.painted,[0.57,0.61,0.56])
    s.box([41.28,1.70,-4.8],[0.018,0.16,1.25],.painted,[0.31,0.36,0.33])
    // Living area: a low modular sofa, upholstered cushions, a slim media
    // wall and coffee table. Every grounded part stays inside its collider.
    let upholstery: V3 = [0.48,0.51,0.48]
    furnish(KavyaBungalow.sofa,0.08,0.35,.wood,[0.28,0.25,0.21])
    s.box([41.63,0.76,-5.1],[0.25,0.90,3.36],.painted,upholstery * 0.92)
    for z: Float in [-6.2,-5.1,-4.0] {
      s.box([42.14,0.44,z],[0.99,0.19,1.05],.painted,upholstery)
      s.box([41.82,0.72,z],[0.26,0.46,1.02],.painted,upholstery * 1.05)
    }
    for z: Float in [-6.69,-3.51] {
      s.box([42.10,0.58,z],[1.12,0.48,0.17],.painted,upholstery * 0.96)
    }
    furnish(KavyaBungalow.coffeeTable,0.05,0.10,.metal,trim)
    for x: Float in [44.08,45.32] { for z: Float in [-5.32,-4.48] {
      s.box([x,0.25,z],[0.055,0.35,0.055],.metal,trim)
    }}
    s.box([44.7,0.46,-4.9],[1.38,0.08,0.96],.cement,[0.67,0.66,0.62])
    s.box([46.4,0.058,-4.9],[3.8,0.012,4.2],.painted,[0.53,0.52,0.47])
    furnish(KavyaBungalow.televisionConsole,0.125,0.61,.wood,wood)
    s.box([47.9,0.63,-1.0],[1.10,0.06,0.42],.cement,[0.65,0.64,0.60])
    // Television is wall mounted; it is decoration, not an interactive screen.
    s.box([47.9,1.33,-0.76],[1.95,1.10,0.07],.metal,trim)
    s.box([47.9,1.33,-0.715],[1.86,1.01,0.025],.window,[0.055,0.075,0.075])
    // Flush-front kitchen cabinetry, integrated refrigerator, induction hob,
    // inset sink and a compact island; fixtures fit the same collision bounds.
    furnish(KavyaBungalow.kitchenCounter,0.04,0.88,.painted,[0.62,0.62,0.59])
    s.box([55.8,0.91,-7.15],[5.55,0.06,0.92],.cement,[0.73,0.72,0.68])
    for x: Float in [53.5,54.6,55.7,56.8] {
      s.box([x,0.45,-6.63],[1.02,0.72,0.025],.painted,[0.65,0.65,0.61])
      s.box([x+0.31,0.64,-6.605],[0.16,0.025,0.025],.metal,trim)
    }
    s.box([58.12,1.22,-7.12],[0.91,2.36,0.94],.metal,[0.36,0.37,0.36])
    s.box([58.12,1.38,-6.64],[0.88,0.028,0.025],.painted,trim)
    s.box([57.84,1.62,-6.62],[0.035,0.45,0.03],.metal,trim)
    s.box([53.7,0.951,-7.15],[1.0,0.02,0.53],.metal,[0.40,0.42,0.40])
    s.box([53.7,1.15,-7.50],[0.06,0.45,0.06],.metal,[0.55,0.55,0.52])
    s.box([53.7,1.34,-7.39],[0.06,0.06,0.27],.metal,[0.55,0.55,0.52])
    // Upper cabinets sit on the solid east wall rather than covering the
    // glazed opening. Their shared footprint also blocks walking and camera.
    let upper = KavyaBungalow.kitchenWallCabinet
    for z: Float in [-5.2,-4.05,-2.9] {
      s.box([(upper.lower.x+upper.upper.x)/2,2.02,z],
            [upper.upper.x-upper.lower.x,0.78,1.10],.wood,wood)
      s.box([upper.lower.x+0.018,1.92,z+0.31],[0.03,0.18,0.035],.metal,trim)
    }
    furnish(KavyaBungalow.kitchenIsland,0.04,0.84,.wood,wood)
    s.box([55,0.89,-4.25],[2.0,0.10,0.91],.cement,pale)
    s.box([55,0.952,-4.25],[1.3,0.025,0.64],.window,[0.055,0.075,0.075])
    for x: Float in [54.7,55.3] { s.box([x,0.97,-4.25],[0.33,0.015,0.33],.metal,[0.16,0.18,0.18]) }
    s.box([55,2.64,-4.25],[1.42,0.16,0.78],.metal,[0.20,0.22,0.21])
    s.box([55,2.83,-4.25],[0.56,0.22,0.34],.metal,[0.20,0.22,0.21])
    // Bedroom: a 2.05 m king bed with distinct mattress, pillows and headboard.
    furnish(KavyaBungalow.bed,0.04,0.35,.wood,wood)
    s.box([43.025,0.45,4.225],[1.97,0.20,1.96],.painted,[0.79,0.77,0.69])
    s.box([43.025,0.59,4.68],[1.92,0.10,0.95],.painted,[0.32,0.43,0.44])
    for x: Float in [42.55,43.50] { s.box([x,0.60,3.49],[0.77,0.12,0.43],.painted,[0.88,0.84,0.75]) }
    // Upholstered headboard, wall-mounted sconces and calm neutral bedding.
    s.box([43.025,0.74,3.20],[2.05,1.20,0.12],.painted,[0.38,0.39,0.36])
    for x: Float in [42.25,43.80] {
      s.box([x,1.36,3.17],[0.08,0.40,0.06],.metal,trim)
      s.box([x,1.18,3.13],[0.16,0.11,0.12],.lampDiffuser,[0.92,0.81,0.65])
    }
    s.box([43,1.75,0.13],[1.7,0.95,0.04],.wood,trim)
    s.box([43,1.75,0.16],[1.56,0.81,0.04],.painted,[0.38,0.47,0.40])
    // Wardrobe remains a physical cabinet; its open front and rails provide a
    // narrow integration point for clothing assets owned by the wardrobe system.
    let w = KavyaBungalow.wardrobe
    furnish(w,0.04,0.12,.wood,wood)
    s.box([46.3,2.35,7.35],[3.0,0.10,0.70],.wood,wood)
    for x: Float in [44.84,47.76] { s.box([x,1.25,7.35],[0.10,2.40,0.70],.wood,wood) }
    s.box([46.3,1.25,7.66],[3.0,2.40,0.08],.wood,[0.26,0.16,0.10])
    s.box([46.3,1.92,7.25],[2.8,0.04,0.04],.metal,[0.57,0.56,0.51])
    s.box([46.3,0.48,7.35],[2.8,0.06,0.64],.wood,wood)
    // Bathroom: distinct toilet, seat, cistern, basin and wall-mounted taps.
    furnish(KavyaBungalow.toilet,0.04,0.38,.painted,pale)
    s.box([57.18,0.44,6.30],[0.68,0.12,0.85],.painted,[0.88,0.88,0.84])
    s.box([57.18,0.75,7.01],[0.76,0.66,0.32],.painted,[0.85,0.85,0.80])
    furnish(KavyaBungalow.washbasin,0.04,0.73,.wood,[0.55,0.50,0.43])
    s.box([53.65,0.80,7.34],[1.16,0.16,0.60],.painted,[0.90,0.90,0.85])
    s.box([53.65,1.01,7.60],[0.08,0.28,0.08],.metal,[0.55,0.55,0.52])
    s.box([53.65,1.57,7.75],[1.05,0.90,0.05],.window,[0.35,0.46,0.45])
    // Wall-mounted shower fittings remain outside the circulation path.
    s.box([58.70,1.78,4.45],[0.04,1.30,0.04],.metal,[0.60,0.61,0.58])
    s.box([58.58,2.39,4.45],[0.26,0.05,0.05],.metal,[0.60,0.61,0.58])
    s.box([58.47,2.35,4.45],[0.22,0.06,0.30],.metal,[0.60,0.61,0.58])
    s.box([58.70,1.18,4.45],[0.06,0.12,0.12],.metal,[0.60,0.61,0.58])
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
