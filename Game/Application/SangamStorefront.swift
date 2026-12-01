import AegisCore
import MonsoonWorld
import simd

/// Exterior dimensions are shared with the weather shelter for this entrance.
enum SangamStorefront {
  static func canopyBounds(_ shop: RegionalShops.Shop) -> Bounds {
    let front = shop.interior.bounds.lower.x
    let z = shop.entry.y
    return Bounds([front - 1.80, z - 3.25], [front, z + 3.25])
  }

  static let outerCanopyHeight: Float = 2.36
  static let innerCanopyHeight: Float = 2.61

  /// Camera-only conservative volume around the thin sloped fabric.
  static let cameraOccluders: CameraOccluders = {
    let shop = RegionalShops.sangam
    let bounds = canopyBounds(shop)
    let origin = SIMD3<Float>(bounds.lower.x, shop.floorY, bounds.lower.y)
    let lower = SIMD3<Float>(0, outerCanopyHeight - 0.025, 0)
    let upper = SIMD3<Float>(bounds.upper.x-bounds.lower.x, innerCanopyHeight+0.04,
                             bounds.upper.y-bounds.lower.y)
    guard let volume = CameraOccluders.Volume(lower:lower,upper:upper),
          let result = CameraOccluders([volume],origin:origin) else {
      preconditionFailure("Invalid Sangam shop canopy")
    }
    return result
  }()
}

extension QuarterStreetscape {
  mutating func sangamStorefront(_ shop: RegionalShops.Shop) {
    let front = shop.interior.bounds.lower.x
    let z = shop.entry.y
    let floor = shop.floorY
    let canopy = SangamStorefront.canopyBounds(shop)
    let green: V3 = [0.16, 0.29, 0.23]
    let trim: V3 = [0.29, 0.20, 0.13]
    let cream: V3 = [0.77, 0.69, 0.51]

    // Framed sign remains above the canopy, visible from the approach.
    box([front - 0.08, floor + 2.85, z], [0.12, 0.62, 7.05], .painted, green)
    for side: Float in [-1, 1] {
      box([front - 0.15, floor + 2.85, z + side * 3.52], [0.04, 0.62, 0.045], .wood, trim)
    }
    for height: Float in [2.54, 3.16] {
      box([front - 0.15, floor + height, z], [0.04, 0.045, 7.08], .wood, trim)
    }
    letters("SANGAM PROVISIONS", x: front - 0.16, y: floor + 2.85, z: z, side: -1, pitch: 0.07)

    // Sloped fabric panels sit above walking height; each panel is a continuous
    // quad so it can share the same shelter footprint as the rain simulation.
    let count = 10
    let nearY = floor + SangamStorefront.innerCanopyHeight
    let outerY = floor + SangamStorefront.outerCanopyHeight
    let width = canopy.upper.y - canopy.lower.y
    for index in 0..<count {
      let a = canopy.lower.y + width * Float(index) / Float(count)
      let b = canopy.lower.y + width * Float(index + 1) / Float(count)
      let tint = index.isMultiple(of: 2) ? green : cream
      quad([canopy.lower.x, outerY, a], [canopy.lower.x, outerY, b],
           [canopy.upper.x, nearY, b], [canopy.upper.x, nearY, a], .painted, tint)
      quad([canopy.lower.x, outerY - 0.025, b], [canopy.lower.x, outerY - 0.025, a],
           [canopy.upper.x, nearY - 0.025, a], [canopy.upper.x, nearY - 0.025, b], .painted, tint * 0.83)
      // A short valance makes the silhouette legible from below.
      box([canopy.lower.x, outerY - 0.065, (a + b) / 2], [0.055, 0.13, b - a], .painted, tint)
    }
    box([canopy.lower.x, outerY + 0.015, z], [0.065, 0.045, width], .metal, [0.28, 0.30, 0.26])
    box([front - 0.055, floor + 2.45, z], [0.09, 0.10, 2.02], .wood, trim)
    for side: Float in [-1, 1] {
      // Jamb faces stay outside the 1.8 m clear doorway.
      box([front - 0.055, floor + 1.22, z + side * 0.96], [0.09, 2.44, 0.10], .wood, trim)

      // Folded shutters and framed panels sit against the solid front wall.
      let panelZ = z + side * 2.10
      box([front - 0.04, floor + 1.20, panelZ], [0.075, 2.18, 1.60], .wood, [0.29, 0.21, 0.15])
      box([front - 0.085, floor + 1.20, panelZ], [0.035, 2.00, 1.43], .painted, [0.26, 0.35, 0.29])
      for slat in 0..<8 {
        let y = floor + 0.35 + Float(slat) * 0.23
        box([front - 0.108, y, panelZ], [0.025, 0.035, 1.39], .wood, [0.34, 0.28, 0.19])
      }
    }
  }
}
