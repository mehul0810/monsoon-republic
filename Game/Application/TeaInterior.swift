import AegisCore
import simd

extension QuarterStreetscape {
  /// Flush service-wall finishes stay inside the existing wall collision margin.
  mutating func teaInterior(_ room: StreetInterior) {
    let bounds = room.bounds
    let inset = StreetInterior.wallThickness
    let x0 = bounds.lower.x + inset
    let x1 = bounds.upper.x - inset
    let z0 = bounds.lower.y + inset
    let z1 = bounds.upper.y - inset
    let tile = V3(0.45, 0.52, 0.48)
    let grout = V3(0.29, 0.34, 0.30)
    let trim = V3(0.15, 0.25, 0.22)
    let timber = V3(0.27, 0.15, 0.08)
    let low: Float = 0.09
    let high: Float = 1.05

    // A single glazed field with narrow joints avoids separate tile boxes.
    for sign: Float in [-1, 1] {
      let wall = sign < 0 ? z0 : z1
      let face = wall - sign * 0.006
      let joints = wall - sign * 0.009
      func strip(_ a: Float, _ b: Float, _ bottom: Float, _ top: Float, _ z: Float, _ color: V3) {
        if sign < 0 {
          quad([a, bottom, z], [b, bottom, z], [b, top, z], [a, top, z], .glazedTile, color)
        } else {
          quad([b, bottom, z], [a, bottom, z], [a, top, z], [b, top, z], .glazedTile, color)
        }
      }
      strip(x0, x1, low, high, face, tile)
      let columns = Int((x1 - x0) / 0.30)
      for column in 1..<max(1, columns + 1) {
        let x = x0 + Float(column) * 0.30
        if x < x1 { strip(x - 0.002, x + 0.002, low, high, joints, grout) }
      }
      for row in 1..<4 {
        let y = low + Float(row) * 0.24
        strip(x0, x1, y - 0.002, y + 0.002, joints, grout)
      }
      strip(x0, x1, high, high + 0.045, joints, trim)
      strip(x0, x1, low - 0.025, low, joints, trim)
    }

    // Continue the dado on the back wall behind the existing counter and backsplash.
    let back = x1 - 0.006
    let backJoint = x1 - 0.009
    func rear(_ a: Float, _ b: Float, _ bottom: Float, _ top: Float, _ x: Float, _ color: V3) {
      quad([x, bottom, a], [x, bottom, b], [x, top, b], [x, top, a], .glazedTile, color)
    }
    rear(z0, z1, low, high, back, tile)
    for column in 1..<max(1, Int((z1 - z0) / 0.30) + 1) {
      let z = z0 + Float(column) * 0.30
      if z < z1 { rear(z - 0.002, z + 0.002, low, high, backJoint, grout) }
    }
    for row in 1..<4 {
      let y = low + Float(row) * 0.24
      rear(z0, z1, y - 0.002, y + 0.002, backJoint, grout)
    }
    rear(z0, z1, high, high + 0.045, backJoint, trim)

    // A single painted tea menu on the end wall, away from the service shelf.
    let left: Float = 13.0
    let right: Float = 16.1
    let bottom: Float = 1.57
    let top: Float = 2.72
    let board = z1 - 0.015
    let ink = z1 - 0.020
    func panel(_ a: Float, _ b: Float, _ low: Float, _ high: Float, _ z: Float, _ color: V3) {
      quad([b, low, z], [a, low, z], [a, high, z], [b, high, z], .painted, color)
    }
    panel(left, right, bottom, top, board, timber)
    panel(left + 0.045, right - 0.045, bottom + 0.045, top - 0.045, ink, [0.075, 0.15, 0.125])
    for (text, y) in [
      ("CUTTING CHAI", Float(2.40)), ("MASALA CHAI", Float(2.10)), ("BISCUITS", Float(1.80)),
    ] {
      let pitch: Float = 0.032
      let width = Float(text.count * 6 - 1) * pitch
      // From inside the room the viewer faces +Z, so screen-right is -X.
      let start = (left + right + width) * 0.5
      for (index, char) in text.enumerated() {
        for (row, bits) in (Self.alphabet[char] ?? []).enumerated() {
          var column = 0
          while column < 5 {
            if bits & (16 >> column) == 0 {
              column += 1
              continue
            }
            var end = column + 1
            while end < 5 && bits & (16 >> end) != 0 { end += 1 }
            let a = start - Float(index * 6 + end) * pitch
            let b = start - Float(index * 6 + column) * pitch
            let rowY = y + Float(3 - row) * pitch - pitch / 2
            panel(a, b, rowY, rowY + pitch, ink - 0.003, [0.87, 0.82, 0.68])
            column = end
          }
        }
      }
    }
  }
}
