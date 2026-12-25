import AegisCore
import simd

/// Existing east-side hospital frontage and west-side ticket counter. Furniture
/// footprints are shared by rendering and pedestrian movement.
enum QuarterLandmarks {
  static let hospital = 3
  static let tickets = 1
  static let reception = Bounds([17.45, -19.92], [18.22, -16.85])
  static let seats = Bounds([13.02, -13.08], [16.18, -12.46])
  static let ticketDesk = Bounds([-17.6, -15.7], [-16.88, -10.01])
  static let furniture = [reception, seats, ticketDesk]
  static let van = SIMD2<Float>(5.78, -20.1)
  static let auto = SIMD2<Float>(-5.87, -11.4)
  static let parking = [
    Bounds(van - [0.97, 2.25], van + [0.97, 2.25]),
    Bounds(auto - [0.75, 1.49], auto + [0.75, 1.49]),
  ]
}

extension QuarterStreetscape {
  static let alphabet: [Character: [Int]] = [
      "N": [17, 25, 21, 19, 17, 17, 17], "I": [14, 4, 4, 4, 4, 4, 14],
      "R": [30, 17, 17, 30, 20, 18, 17],
      "A": [14, 17, 17, 31, 17, 17, 17], "H": [17, 17, 17, 31, 17, 17, 17],
      "O": [14, 17, 17, 17, 17, 17, 14],
      "S": [15, 16, 16, 14, 1, 1, 30], "P": [30, 17, 17, 30, 16, 16, 16],
      "T": [31, 4, 4, 4, 4, 4, 4],
      "L": [16, 16, 16, 16, 16, 16, 31], "C": [15, 16, 16, 16, 16, 16, 15],
      "K": [17, 18, 20, 24, 20, 18, 17],
      "E": [31, 16, 16, 30, 16, 16, 31], "Y": [17, 17, 10, 4, 4, 4, 4],
      "B": [30,17,17,30,17,17,30], "D": [30,17,17,17,17,17,30],
      "F": [31,16,16,30,16,16,16], "G": [15,16,16,23,17,17,15],
      "J": [7,2,2,2,2,18,12], "M": [17,27,21,21,17,17,17],
      "U": [17,17,17,17,17,17,14], "V": [17,17,17,17,10,10,4],
      "W": [17,17,17,21,21,27,17], "X": [17,17,10,4,10,17,17],
      "Z": [31,1,2,4,8,16,31],
    ]
  // Single-colour cut enamel lettering on the two public entrances.
  mutating func letters(_ text: String, x: Float, y: Float, z: Float, side: Float, pitch: Float) {
    let width = Float(text.count * 6 - 1) * pitch
    for (i, char) in text.enumerated() {
      for (row, bits) in (Self.alphabet[char] ?? []).enumerated() {
        for col in 0..<5 where bits & (16 >> col) != 0 {
          let along = (Float(i * 6 + col) + 0.5) * pitch - width / 2
          box(
            [x, y + Float(3 - row) * pitch, z - side * along], [0.022, pitch * 1.01, pitch * 1.01],
            .painted, [0.90, 0.90, 0.82])
        }
      }
    }
  }

  mutating func publicRoom(_ room: StreetInterior, hospital: Bool) {
    let b = room.bounds
    let side: Float = room.facingNegativeX ? -1 : 1
    let edge = side < 0 ? b.lower.x : b.upper.x
    let doorZ = (room.doorway.lower.y + room.doorway.upper.y) / 2
    let paper = V3(0.70, 0.68, 0.58)
    let accent: V3 = hospital ? [0.055, 0.245, 0.29] : [0.38, 0.15, 0.075]
    for panel in room.walls { wall(panel, 0, 3.4, .plaster, paper) }
    wall(room.doorway, 2.66, 3.4, .plaster, paper)
    wall(b, 0, 0.037, .shopFloor, hospital ? [0.54, 0.57, 0.52] : [0.38, 0.29, 0.20])
    wall(b, 3.4, 3.62, .cement, [0.49, 0.475, 0.43])
    for panel in room.streetFacingWalls {
      let z = (panel.lower.y + panel.upper.y) / 2
      let span = panel.upper.y - panel.lower.y
      box([edge + side * 0.05, 0.42, z], [0.11, 0.80, span], .glazedTile, accent * 0.85)
      if span > 1.3 {
        box(
          [edge + side * 0.074, 1.62, z], [0.13, 1.26, span - 0.35], .metal, [0.24, 0.26, 0.245])
        box(
          [edge + side * 0.15, 1.62, z], [0.035, 1.12, span - 0.51], .window, [0.18, 0.30, 0.31])
        box([edge + side * 0.18, 1.60, z], [0.056, 1.17, 0.054], .metal, [0.20, 0.23, 0.21])
      }
    }
    // Closed return walls have a durable painted plinth, coping and
    // high-level ventilation panels, rather than a featureless continuation
    // of the street facade. All projections are shallow/non-interactive;
    // the authored street entrance and interior wall hulls stay untouched.
    let spanX = b.upper.x - b.lower.x
    let centerX = (b.upper.x + b.lower.x) * 0.5
    for end: Float in [-1,1] {
      let z = end < 0 ? b.lower.y : b.upper.y
      box([centerX,0.39,z+end*0.018],[spanX-0.10,0.74,0.055],
          .glazedTile,accent*0.70)
      box([centerX,0.79,z+end*0.039],[spanX-0.1,0.06,0.11],
          .cement,paper*0.66)
      box([centerX,3.23,z+end*0.07],[spanX-0.10,0.14,0.23],
          .cement,paper*0.72)
      guard spanX > 5 else { continue }
      for offset: Float in [-0.27,0.0,0.27] {
        let x = centerX+offset*spanX
        let y: Float = 2.23
        box([x,y,z+end*0.038],[1.23,0.87,0.086],.metal,[0.22,0.24,0.23])
        box([x,y,z+end*0.092],[1.08,0.73,0.032],.painted,[0.10,0.13,0.13])
        for slat in 0..<5 {
          box([x,y-0.28+Float(slat)*0.14,z+end*0.120],
              [1.09,0.042,0.035],.metal,paper*0.68)
        }
        box([x,y+0.46,z+end*0.12],[1.46,0.075,0.30],.cement,paper*0.70)
      }
    }
    box([edge + side * 0.46, 2.73, doorZ], [1.18, 0.115, 3.48], .metal, accent)
    box(
      [edge + side * 1.01, 3.035, doorZ], [0.17, 0.61, hospital ? 5.58 : 5.16], .painted, accent)
    letters(
      hospital ? "NIRA HOSPITAL" : "CITY TICKETS", x: edge + side * 1.112, y: 3.035, z: doorZ,
      side: side, pitch: 0.060)
    let desk = hospital ? QuarterLandmarks.reception : QuarterLandmarks.ticketDesk
    wall(desk, 0.038, 0.99, .wood, [0.37, 0.23, 0.12])
    wall(desk, 0.99, 1.07, .cement, paper)
    let dc = (desk.lower + desk.upper) / 2
    box([dc.x, 1.25, dc.y], [0.12, 0.34, 0.44], .metal, [0.07, 0.09, 0.084])
    if hospital {
      // A continuous teal dado and floor strip guide arrivals from the threshold to reception.
      for panel in room.walls {
        let c = (panel.lower + panel.upper) * 0.5
        let size = panel.upper - panel.lower
        box([c.x, 1.01, c.y], [size.x + 0.028, 0.105, size.y + 0.028], .glazedTile, accent)
        box(
          [c.x, 0.138, c.y], [size.x + 0.034, 0.20, size.y + 0.034], .glazedTile,
          [0.34, 0.43, 0.40])
      }
      box([13.63, 0.0395, -16.14], [6.5, 0.004, 0.091], .marking, accent)
      for z: Float in [-17.78, -18.56, -19.34] {
        box([16.72, 0.040, z], [0.42, 0.003, 0.048], .marking, accent)
      }
      for z in stride(from: Float(-19.85), through: -16.93, by: 0.108) {
        box([17.438, 0.52, z], [0.032, 0.82, 0.046], .wood, [0.29, 0.15, 0.088])
      }
      box([20.77, 2.17, -17.79], [0.042, 0.44, 3.15], .painted, accent)
      letters("RECEPTION", x: 20.74, y: 2.17, z: -17.79, side: -1, pitch: 0.051)
      box([16.68, 2.96, -16.74], [0.049, 0.37, 1.61], .painted, accent)
      letters("NIRA", x: 16.64, y: 2.96, z: -16.74, side: -1, pitch: 0.041)
      for z: Float in [-17.32, -16.16] {
        box([16.68, 3.26, z], [0.020, 0.27, 0.020], .metal, [0.12, 0.14, 0.13])
      }
      // A set-back ward above reception carries the cell installation.
      box([16.6, 5.27, -17], [6.5, 3.30, 6.2], .plaster, paper)
      box([16.6, 7.02, -17], [6.7, 0.20, 6.4], .cement, [0.44, 0.46, 0.45])
      for z: Float in [-18.9, -17, -15.1] {
        box([13.32, 5.35, z], [0.09, 1.25, 1.42], .window, [0.16, 0.29, 0.32])
        box([13.21, 4.70, z], [0.31, 0.09, 1.53], .cement, paper)
      }
      for i in 0..<4 {
        let x = 13.40 + Float(i) * 0.80
        box([x, 0.48, -12.78], [0.67, 0.09, 0.54], .painted, accent)
        box([x, 0.81, -12.51], [0.67, 0.64, 0.08], .painted, accent)
        for side: Float in [-1, 1] {
          box([x + side * 0.23, 0.25, -12.75], [0.044, 0.42, 0.43], .metal, [0.23, 0.25, 0.24])
        }
      }
      box([20.77, 1.60, -17.8], [0.04, 1.15, 2.13], .wood, [0.40, 0.24, 0.12])
      for dz: Float in [-0.55, 0, 0.55] {
        box([20.73, 1.60, -17.8 + dz], [0.026, 0.71, 0.45], .painted, paper)
      }
    } else {
      // A divided ticket grille above the public counter.
      for z in stride(from: Float(-15.6), through: -10.05, by: 0.34) {
        box([-17.18, 1.92, z], [0.031, 1.40, 0.031], .metal, [0.16, 0.19, 0.18])
      }
      for y: Float in [1.33, 1.88, 2.53] {
        box([-17.18, y, -12.855], [0.035, 0.04, 5.51], .metal, [0.16, 0.19, 0.18])
      }
    }
    let c = (b.lower + b.upper) / 2
    for offset: Float in [-1.7, 1.7] {
      box([c.x, 3.34, c.y + offset], [1.42, 0.10, 0.24], .lampDiffuser, [0.82, 0.83, 0.70])
    }
  }
}
