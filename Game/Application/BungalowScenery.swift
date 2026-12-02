import AegisCore
import MonsoonWorld
import simd

/// Original, bounded home geometry. Walk-blocking objects use the corresponding
/// KavyaBungalow bounds, keeping rendered edges and collision in agreement.
extension QuarterStreetscape {
  static func bungalow() -> QuarterStreetscape {
    var s = QuarterStreetscape()
    let plaster: V3 = [0.71,0.65,0.53], trim: V3 = [0.36,0.23,0.15]
    let pale: V3 = [0.75,0.72,0.62], wood: V3 = [0.38,0.23,0.13]
    let stone: V3 = [0.48,0.47,0.42]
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
    s.box([50,0.050,-12.85],[2.2,0.06,9.7],.cement,[0.58,0.56,0.49])
    for z in stride(from: Float(-17), through: Float(-8.5), by: 0.72) {
      s.box([50,0.084,z],[2.05,0.008,0.022],.painted,[0.35,0.34,0.30])
    }
    // A level rear terrace meets the house; the pool sits inside its surface.
    s.box([50,0.048,13.2],[21,0.04,10.8],.cement,[0.55,0.52,0.46])
    for x in stride(from: Float(40), through: Float(60), by: 1.0) {
      s.box([x,0.071,9.0],[0.012,0.004,2.1],.painted,[0.39,0.37,0.33])
    }
    // Simple roof/parapet and real walkable openings in the shell and partitions.
    for b in KavyaBungalow.walls { solid(b,0.04,3.0,.plaster,plaster) }
    for opening in [KavyaBungalow.frontDoor,KavyaBungalow.backDoor] {
      solid(opening,2.35,3.0,.plaster,plaster)
    }
    for x: Float in [48.8,51.2] { for z: Float in [-4.4,3.0] {
      s.box([x,2.68,z],[0.20,0.64,2.0],.plaster,plaster)
      for edge: Float in [-1,1] { s.box([x,1.22,z+edge*0.98],[0.26,2.36,0.08],.wood,trim) }
    }}
    s.box([50,0.04,0],[18,0.04,16],.shopFloor,[0.59,0.55,0.47])
    s.box([50,3.08,0],[18.5,0.16,16.5],.cement,[0.52,0.48,0.40])
    // Low-pitch, two-slope roof sits above the actual interior ceiling. Its
    // visible seams use narrow strips rather than intersecting coplanar boxes.
    let roof: V3 = [0.38,0.21,0.15], roofEdge: V3 = [0.25,0.15,0.12]
    s.quad([40.8,3.18,-8.3],[40.8,3.18,8.3],[50,4.76,8.3],[50,4.76,-8.3],.painted,roof)
    s.quad([50,4.76,-8.3],[50,4.76,8.3],[59.2,3.18,8.3],[59.2,3.18,-8.3],.painted,roof * 0.90)
    s.quad([40.8,3.18,-8.3],[49.96,4.76,-8.3],[50.04,4.76,-8.3],[59.2,3.18,-8.3],.painted,plaster)
    s.quad([59.2,3.18,8.3],[50.04,4.76,8.3],[49.96,4.76,8.3],[40.8,3.18,8.3],.painted,plaster)
    s.box([50,4.78,0],[0.12,0.10,16.8],.painted,roofEdge)
    for index in 0...10 {
      let dx = Float(index) * 0.85
      for sign: Float in [-1,1] {
        let x = 50 + sign * dx
        let y = 4.76 - dx * (1.58 / 9.2) + 0.012
        s.box([x,y,0],[0.025,0.018,16.6],.painted,roofEdge)
      }
    }
    for z: Float in [-8.12,8.12] {
      s.box([50,2.5,z],[2.24,0.10,0.17],.wood,trim)
      for x: Float in [48.96,51.04] { s.box([x,1.22,z],[0.09,2.4,0.17],.wood,trim) }
    }
    // Front facade: shallow divided windows and a broad covered veranda.
    for x: Float in [44.3,55.7] {
      s.box([x,1.48,-8.13],[3.2,1.45,0.10],.window,[0.17,0.28,0.29])
      for edge: Float in [-1,0,1] { s.box([x+edge*1.52,1.48,-8.20],[0.08,1.58,0.10],.wood,trim) }
      for y: Float in [0.72,1.48,2.24] { s.box([x,y,-8.20],[3.12,0.07,0.10],.wood,trim) }
    }
    // Shallow plinth and projecting window sills give the street elevation depth.
    for (center,span): (Float,Float) in [(45,8),(55,8)] {
      s.box([center,0.31,-8.12],[span,0.54,0.14],.castConcrete,[0.46,0.43,0.38])
      s.box([center,0.60,-8.14],[span,0.06,0.18],.cement,[0.62,0.58,0.51])
    }
    for x: Float in [44.3,55.7] {
      s.box([x,0.70,-8.28],[3.45,0.10,0.30],.cement,[0.59,0.55,0.49])
      s.box([x,2.30,-8.26],[3.45,0.12,0.25],.wood,trim)
      // Fine inner grille remains in the decorative glazed plane.
      for dx: Float in [-0.76,0.76] {
        s.box([x+dx,1.48,-8.21],[0.035,1.38,0.04],.wood,[0.46,0.31,0.20])
      }
    }
    let veranda = KavyaBungalow.verandaRoof
    let verandaCenter = (veranda.lower + veranda.upper) / 2
    let verandaSize = veranda.upper - veranda.lower
    s.box([verandaCenter.x,KavyaBungalow.verandaRoofTop-0.09,verandaCenter.y],
          [verandaSize.x,0.18,verandaSize.y],.wood,[0.34,0.24,0.18])
    s.box([50,2.81,-10.11],[11.6,0.16,0.10],.wood,[0.23,0.16,0.11])
    for x in stride(from: Float(44.7), through: Float(55.3), by: 0.66) {
      s.box([x,2.63,-9.03],[0.08,0.07,2.0],.wood,[0.27,0.19,0.13])
    }
    for column in KavyaBungalow.verandaColumns {
      let center = (column.lower + column.upper) / 2
      let size = column.upper - column.lower
      s.box([center.x,1.39,center.y],[0.17,2.70,0.17],.wood,trim)
      s.box([center.x,0.16,center.y],[size.x,0.24,size.y],.cement,[0.49,0.45,0.39])
      s.box([center.x,2.57,center.y],[size.x,0.12,size.y],.wood,[0.26,0.18,0.12])
    }
    // Ceiling lights and framed pieces are above the walkable path.
    for x: Float in [44.7,50,55.3] { for z: Float in [-4,4] {
      s.box([x,2.97,z],[0.55,0.06,0.30],.lampDiffuser,[0.96,0.88,0.72])
    }}
    for x: Float in [43.5,46] {
      s.box([x,1.75,-7.76],[1.35,0.85,0.04],.wood,trim)
      s.box([x,1.75,-7.72],[1.23,0.73,0.04],.painted,[0.34,0.49,0.44])
    }
    // Windows are decorative, opaque glazing in this early scene.
    for x: Float in [44.3,55.7] {
      s.box([x,1.48,-7.76],[3.1,1.4,0.04],.window,[0.19,0.30,0.30])
      for edge: Float in [-1,0,1] { s.box([x+edge*1.48,1.48,-7.72],[0.06,1.40,0.04],.wood,trim) }
    }
    // Living room: sofa, table, low television console and rug.
    furnish(KavyaBungalow.sofa,0.04,0.48,.wood,wood)
    s.box([42.1,0.64,-5.1],[1.15,0.35,3.25],.painted,[0.40,0.47,0.41])
    s.box([41.65,1.04,-5.1],[0.25,0.85,3.25],.painted,[0.38,0.44,0.38])
    furnish(KavyaBungalow.coffeeTable,0.04,0.49,.wood,wood)
    s.box([46.4,0.058,-4.9],[3.8,0.012,4.2],.painted,[0.50,0.42,0.32])
    furnish(KavyaBungalow.televisionConsole,0.125,0.875,.wood,wood)
    s.box([47.9,1.15,-1.0],[1.1,0.62,0.08],.painted,[0.08,0.10,0.11])
    // Kitchen counters, sink, tap, hob and dining island.
    furnish(KavyaBungalow.kitchenCounter,0.04,0.88,.wood,[0.48,0.43,0.35])
    s.box([55.8,0.91,-7.15],[5.55,0.06,0.92],.cement,[0.69,0.67,0.60])
    for x: Float in [53.5,54.6,55.7,56.8,57.9] {
      s.box([x,0.45,-6.63],[0.96,0.71,0.035],.wood,[0.43,0.33,0.24])
      s.box([x+0.33,0.61,-6.60],[0.20,0.035,0.035],.metal,[0.57,0.55,0.49])
      s.box([x,2.03,-7.72],[1.0,0.82,0.12],.wood,[0.43,0.33,0.24])
    }
    s.box([53.7,0.951,-7.15],[1.0,0.02,0.53],.metal,[0.38,0.40,0.38])
    s.box([53.7,1.15,-7.50],[0.06,0.45,0.06],.metal,[0.55,0.55,0.51])
    for x: Float in [56.5,57.2] { s.box([x,0.95,-7.1],[0.42,0.02,0.42],.painted,[0.12,0.13,0.13]) }
    furnish(KavyaBungalow.kitchenIsland,0.04,0.84,.wood,wood)
    s.box([55,0.89,-4.25],[2.05,0.10,0.95],.cement,pale)
    // Bedroom: a 2.05 m king bed with distinct mattress, pillows and headboard.
    furnish(KavyaBungalow.bed,0.04,0.35,.wood,wood)
    s.box([43.025,0.45,4.225],[1.97,0.20,1.96],.painted,[0.79,0.77,0.69])
    s.box([43.025,0.59,4.68],[1.92,0.10,0.95],.painted,[0.32,0.43,0.44])
    for x: Float in [42.55,43.50] { s.box([x,0.60,3.49],[0.77,0.12,0.43],.painted,[0.88,0.84,0.75]) }
    s.box([43.025,0.74,3.20],[2.05,1.20,0.12],.wood,wood)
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
