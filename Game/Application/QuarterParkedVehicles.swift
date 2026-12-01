import simd

extension QuarterStreetscape {
  mutating func parkedVehicles() {
    let iron = V3(0.08, 0.084, 0.078)
    let chrome = V3(0.49, 0.48, 0.43)
    let tyre = V3(0.028, 0.031, 0.03)
    let milk = V3(0.73, 0.735, 0.645)
    func base(_ p: SIMD2<Float>) -> V3 { V3(p.x, 0.038, p.y) }
    let van = base(QuarterLandmarks.van)
    let auto = base(QuarterLandmarks.auto)
    // Axis along X. Closed hubs, curved tire shoulders and a recessed rim.
    func wheel(_ c: V3, _ r: Float, _ width: Float) {
      let rings: [(Float, Float, Finish, V3)] = [
        (-0.51, 0.06, .metal, chrome), (-0.51, 0.51, .metal, chrome), (-0.56, 0.58, .metal, iron),
        (-0.54, 0.81, .painted, tyre), (-0.40, 0.98, .painted, tyre),
        (0.40, 0.98, .painted, tyre), (0.54, 0.81, .painted, tyre), (0.56, 0.58, .painted, tyre),
        (0.51, 0.51, .metal, chrome), (0.51, 0.06, .metal, chrome),
      ]
      for j in 0..<24 {
        let a = Float(j) * .pi / 12
        let b = Float(j + 1) * .pi / 12
        func point(_ ring: (Float, Float, Finish, V3), _ t: Float) -> V3 {
          c + [ring.0 * width, ring.1 * r * cos(t), ring.1 * r * sin(t)]
        }
        for (l, h) in zip(rings, rings.dropFirst()) {
          quad(point(l, a), point(l, b), point(h, b), point(h, a), h.2, h.3)
        }
      }
    }
    // Each station describes the width, shoulder and roof of the stamped shell.
    func canopy(_ origin: V3, _ stations: [(Float, Float, Float, Float)], _ pigment: V3) {
      func ring(_ s: (Float, Float, Float, Float)) -> [V3] {
        [
          V3(-s.1, s.2, s.0), V3(-s.1 * 0.97, s.3 - 0.095, s.0), V3(-s.1 * 0.82, s.3, s.0),
          V3(s.1 * 0.82, s.3, s.0), V3(s.1 * 0.97, s.3 - 0.095, s.0), V3(s.1, s.2, s.0),
        ].map { origin + $0 }
      }
      for (a, b) in zip(stations, stations.dropFirst()) {
        let l = ring(a)
        let r = ring(b)
        for j in 0..<5 { quad(l[j], l[j + 1], r[j + 1], r[j], .painted, pigment) }
      }
      for s in [stations.first!, stations.last!] {
        let r = ring(s)
        quad(r[0], r[1], r[4], r[5], .painted, pigment)
        quad(r[1], r[2], r[3], r[4], .painted, pigment)
      }
    }
    // Local delivery van with a high cargo roof, raked windscreen and arch cutouts.
    let green = V3(0.095, 0.32, 0.30)
    canopy(
      van,
      [
        (-2.20, 0.78, 0.66, 0.91), (-1.98, 0.91, 0.66, 1.16), (-1.53, 0.92, 0.66, 1.22),
        (-0.93, 0.90, 0.66, 2.10), (-0.69, 0.90, 0.66, 2.23), (1.95, 0.89, 0.66, 2.23),
        (2.18, 0.85, 0.66, 2.10),
      ], milk)
    quad(
      van + [-0.84, 1.245, -1.538], van + [0.84, 1.245, -1.538],
      van + [0.79, 2.10, -0.955], van + [-0.79, 2.10, -0.955], .window, [0.12, 0.21, 0.226])
    for s: Float in [-1, 1] {
      func v(_ y: Float, _ z: Float) -> V3 { van + [s * 0.925, y, z] }
      quad(
        v(1.26, -1.43), v(2.065, -0.89), v(2.065, -0.19), v(1.26, -0.19), .window,
        [0.13, 0.21, 0.22])
      box(van + [s * 0.921, 1.14, 0.38], [0.025, 0.134, 3.47], .painted, green)
      box(van + [s * 0.921, 1.02, -0.28], [0.035, 0.038, 0.18], .metal, iron)
      box(van + [s * 0.925, 1.64, 1.77], [0.021, 0.81, 0.021], .metal, chrome)
      box(van + [s * 0.924, 1.64, -0.02], [0.022, 0.81, 0.021], .metal, chrome)
      for z: Float in [-1.37, 1.38] {
        wheel(van + [s * 0.80, 0.31, z], 0.316, 0.22)
        for j in 0..<16 {
          func lip(_ j: Int, _ r: Float) -> V3 {
            let a = Float(j) * .pi / 16
            return van + [s * 0.924, 0.31 + r * sin(a), z + r * cos(a)]
          }
          quad(lip(j, 0.35), lip(j, 0.39), lip(j + 1, 0.39), lip(j + 1, 0.35), .metal, iron)
        }
      }
      box(van + [s * 0.895, 0.51, 0], [0.065, 0.30, 1.99], .painted, milk)
      box(van + [s * 0.62, 0.84, -2.216], [0.28, 0.123, 0.046], .glazedTile, [0.79, 0.82, 0.68])
      box(van + [s * 0.70, 1.12, 2.183], [0.13, 0.36, 0.042], .glazedTile, [0.48, 0.036, 0.031])
    }
    box(van + [0, 0.55, -2.17], [1.71, 0.16, 0.13], .metal, iron)
    box(van + [0, 0.77, -2.224], [0.62, 0.13, 0.03], .metal, iron)
    box(van + [0, 0.57, 2.17], [1.77, 0.15, 0.14], .metal, iron)
    box(van + [0, 1.39, 2.187], [0.026, 1.27, 0.022], .metal, iron)
    for side: Float in [-1, 1] {
      box(van + [side * 0.41, 1.74, 2.188], [0.65, 0.51, 0.022], .window, [0.14, 0.19, 0.19])
      box(van + [side * 0.73, 1.05, 2.19], [0.14, 0.36, 0.035], .glazedTile, [0.57, 0.045, 0.02])
      box(van + [side * 0.90, 0.506, 1.95], [0.07, 0.29, 0.35], .painted, milk)
      box(van + [side * 0.91, 0.506, -1.94], [0.08, 0.29, 0.35], .painted, milk)
    }
    box(van + [0.14, 1.20, 2.205], [0.19, 0.056, 0.044], .metal, iron)
    // Three-wheeled neighborhood auto with open passenger sides and a fabric hood.
    let mango = V3(0.76, 0.46, 0.10)
    let bottle = V3(0.042, 0.255, 0.145)
    wheel(auto + [0, 0.242, -1.1], 0.247, 0.17)
    for s: Float in [-1, 1] { wheel(auto + [s * 0.59, 0.242, 0.89], 0.247, 0.18) }
    canopy(
      auto,
      [
        (-1.43, 0.33, 0.45, 0.73), (-1.20, 0.54, 0.46, 1.04), (-0.91, 0.59, 0.46, 1.09),
        (-0.57, 0.625, 0.46, 0.75),
      ], bottle)
    box(auto + [0, 0.40, 0.31], [1.34, 0.105, 1.90], .metal, iron)
    box(auto + [0, 0.59, 1.245], [1.33, 0.47, 0.20], .painted, bottle)
    box(auto + [0, 0.64, 0.81], [1.22, 0.14, 0.44], .painted, [0.117, 0.072, 0.040])
    box(auto + [0, 0.88, 1.012], [1.19, 0.53, 0.105], .painted, [0.15, 0.091, 0.052])
    box(auto + [0, 0.63, -0.41], [0.49, 0.14, 0.42], .painted, iron)
    box(auto + [0, 0.84, -0.215], [0.49, 0.47, 0.10], .painted, iron)
    canopy(
      auto,
      [
        (-0.99, 0.48, 1.46, 1.58), (-0.63, 0.61, 1.59, 1.76), (0.82, 0.695, 1.61, 1.84),
        (1.37, 0.66, 1.50, 1.70),
      ], mango)
    quad(
      auto + [-0.51, 1.04, -1.07], auto + [0.51, 1.04, -1.07], auto + [0.48, 1.48, -0.95],
      auto + [-0.48, 1.48, -0.95], .window, [0.17, 0.25, 0.23])
    for s: Float in [-1, 1] {
      box(auto + [s * 0.62, 1.09, 1.14], [0.04, 1.16, 0.04], .metal, iron)
      box(auto + [s * 0.58, 1.15, -0.72], [0.036, 0.93, 0.036], .metal, iron)
      box(auto + [s * 0.65, 0.65, 0.79], [0.05, 0.30, 0.88], .painted, bottle)
      box(auto + [s * 0.59, 0.78, 1.357], [0.12, 0.075, 0.04], .glazedTile, [0.49, 0.045, 0.026])
    }
    box(auto + [0, 0.68, -1.438], [0.21, 0.14, 0.043], .glazedTile, [0.79, 0.77, 0.62])
  }
}
