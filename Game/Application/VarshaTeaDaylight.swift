import AegisCore
import Foundation
import MonsoonAssets
import MonsoonWorld
import simd

/// Openings used by both the tea frontage geometry and its interior light field.
enum VarshaTeaApertures {
  static let wallBottom: Float = 0.91
  static let wallTop: Float = 2.47
  static let glassBottom: Float = 0.92
  static let glassTop: Float = 2.46
  static let doorwayTop: Float = 2.85

  static func displayBays(in room: StreetInterior) -> [(center: Float, width: Float)] {
    [(room.bounds.lower.y + 1.28, 1.13), (room.bounds.upper.y - 1.00, 1.26)]
  }
}

/// Six diffuse receiver directions sampled at fixed cell centers in the tea room.
/// Each byte is linear visibility, with X varying fastest in each RGBA volume.
struct VarshaTeaDaylight {
  private struct Aperture {
    let opening: RectangularLightOpening
    let transmission: Float
    let bottom, top, left, right: Float
  }
  let minimum, maximum: SIMD3<Float>
  let dimensions: SIMD3<Int>
  /// Positive X, negative X, positive Y, negative Y.
  let xy: [UInt8]
  /// Positive Z, negative Z, zero, zero.
  let z: [UInt8]

  // Fixed-size little-endian v1: magic, version, dimensions, room bounds and
  // doorway float bits, then both RGBA volumes and an FNV-1a corruption check.
  // Capture after changing the solver with:
  // VARSHA_TEA_DAYLIGHT_CAPTURE=1 swift test --filter VarshaTeaDaylightTests/testCaptureCanonicalField
  private static let magic: [UInt8] = Array("VTDAY001".utf8)
  private static let fieldDimensions = SIMD3(24, 10, 18)
  private static let fileSize = 8 + 4 + 12 + 32 + 24 * 10 * 18 * 8 + 4
  enum ResourceError: Error { case malformed }

  private static func identity(_ room: StreetInterior) -> [UInt32] {
    [
      room.bounds.lower.x, room.bounds.lower.y, room.bounds.upper.x, room.bounds.upper.y,
      room.doorway.lower.x, room.doorway.lower.y, room.doorway.upper.x, room.doorway.upper.y,
    ]
    .map(\.bitPattern)
  }

  private static func append(_ value: UInt32, to bytes: inout [UInt8]) {
    for shift in stride(from: 0, to: 32, by: 8) {
      bytes.append(UInt8(truncatingIfNeeded: value >> shift))
    }
  }

  private static func checksum(_ bytes: ArraySlice<UInt8>) -> UInt32 {
    bytes.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
  }

  static func encoded(layout: StreetLayout, field: Self) -> Data? {
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex], room.facingNegativeX,
      field.dimensions == fieldDimensions,
      field.xy.count == 24 * 10 * 18 * 4, field.z.count == 24 * 10 * 18 * 4
    else { return nil }
    var bytes = magic
    append(1, to: &bytes)
    for value in [24, 10, 18] { append(UInt32(value), to: &bytes) }
    for value in identity(room) { append(value, to: &bytes) }
    bytes.append(contentsOf: field.xy)
    bytes.append(contentsOf: field.z)
    append(checksum(bytes[...]), to: &bytes)
    return Data(bytes)
  }

  static func load(layout: StreetLayout) throws -> Self? {
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex], room.facingNegativeX
    else { return nil }
    let url = try DistrictDecoration.quarterResource("varsha-tea-daylight", extension: "bin")
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var bytes = Data()
    while bytes.count <= fileSize {
      let remaining = fileSize + 1 - bytes.count
      guard let chunk = try handle.read(upToCount: remaining), !chunk.isEmpty else { break }
      bytes.append(chunk)
    }
    return try decode(layout: layout, room: room, data: bytes)
  }

  // Kept internal for malformed-input and geometry-mismatch tests.
  static func decode(layout: StreetLayout, data: Data) throws -> Self? {
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex], room.facingNegativeX
    else { return nil }
    return try decode(layout: layout, room: room, data: data)
  }

  private static func decode(layout: StreetLayout, room: StreetInterior, data: Data) throws -> Self?
  {
    guard data.count == fileSize else { throw ResourceError.malformed }
    let bytes = [UInt8](data)
    func word(_ offset: Int) -> UInt32 {
      (0..<4).reduce(UInt32(0)) { $0 | (UInt32(bytes[offset + $1]) << ($1 * 8)) }
    }
    guard Array(bytes[0..<8]) == magic, word(8) == 1,
      word(12) == 24, word(16) == 10, word(20) == 18,
      checksum(bytes[..<(fileSize - 4)]) == word(fileSize - 4)
    else { throw ResourceError.malformed }
    let storedIdentity = (0..<8).map { word(24 + $0 * 4) }
    let stored = storedIdentity.map { Float(bitPattern: $0) }
    guard stored.allSatisfy(\.isFinite), stored[0] <= stored[2], stored[1] <= stored[3],
      let storedRoom = StreetInterior(
        bounds: Bounds([stored[0], stored[1]], [stored[2], stored[3]]),
        doorCenter: (stored[5] + stored[7]) / 2, doorWidth: stored[7] - stored[5]),
      storedRoom.facingNegativeX, identity(storedRoom) == storedIdentity
    else { throw ResourceError.malformed }
    if storedIdentity != identity(room) { return bake(layout: layout) }
    let wall = StreetInterior.wallThickness
    let minimum = SIMD3<Float>(room.bounds.lower.x + wall, 0.04, room.bounds.lower.y + wall)
    let maximum = SIMD3<Float>(room.bounds.upper.x - wall, 3.36, room.bounds.upper.y - wall)
    let start = 56
    let volume = 24 * 10 * 18 * 4
    return Self(
      minimum: minimum, maximum: maximum, dimensions: fieldDimensions,
      xy: Array(bytes[start..<(start + volume)]),
      z: Array(bytes[(start + volume)..<(start + 2 * volume)]))
  }

  static func bake(layout: StreetLayout) -> Self? {
    guard let room = layout.interiors[DistrictLayout.bootstrapRoomIndex], room.facingNegativeX
    else {
      return nil
    }
    let wall = StreetInterior.wallThickness
    let minimum = SIMD3<Float>(room.bounds.lower.x + wall, 0.04, room.bounds.lower.y + wall)
    let maximum = SIMD3<Float>(room.bounds.upper.x - wall, 3.36, room.bounds.upper.y - wall)
    let bays = VarshaTeaApertures.displayBays(in: room)
    guard minimum.x < maximum.x, minimum.z < maximum.z,
      room.doorway.lower.y < room.doorway.upper.y, room.streetFacingWalls.count == bays.count,
      zip(bays, room.streetFacingWalls).allSatisfy({ bay, wall in
        bay.center - bay.width / 2 >= wall.lower.y && bay.center + bay.width / 2 <= wall.upper.y
      })
    else { return nil }
    let plane = room.doorway.upper.x
    let doorCenter = (room.doorway.lower.y + room.doorway.upper.y) / 2
    let doorHalfWidth = (room.doorway.upper.y - room.doorway.lower.y) / 2
    guard
      let door = RectangularLightOpening(
        center: [plane, VarshaTeaApertures.doorwayTop / 2, doorCenter],
        halfU: [0, 0, doorHalfWidth], halfV: [0, VarshaTeaApertures.doorwayTop / 2, 0])
    else {
      return nil
    }
    let windowHeight = VarshaTeaApertures.glassTop - VarshaTeaApertures.glassBottom
    var openings = [
      Aperture(
        opening: door, transmission: 1, bottom: 0,
        top: VarshaTeaApertures.doorwayTop, left: room.doorway.lower.y, right: room.doorway.upper.y)
    ]
    for bay in bays {
      guard
        let window = RectangularLightOpening(
          center: [
            plane, (VarshaTeaApertures.glassBottom + VarshaTeaApertures.glassTop) / 2, bay.center,
          ],
          halfU: [0, 0, bay.width / 2], halfV: [0, windowHeight / 2, 0])
      else { return nil }
      openings.append(
        Aperture(
          opening: window, transmission: 0.45,
          bottom: VarshaTeaApertures.glassBottom, top: VarshaTeaApertures.glassTop,
          left: bay.center - bay.width / 2, right: bay.center + bay.width / 2))
    }

    let dimensions = SIMD3(24, 10, 18)
    let count = dimensions.x * dimensions.y * dimensions.z
    var xy = [UInt8](repeating: 0, count: count * 4)
    var z = [UInt8](repeating: 0, count: count * 4)
    let axes: [SIMD3<Float>] = [
      [1, 0, 0], [-1, 0, 0], [0, 1, 0],
      [0, -1, 0], [0, 0, 1], [0, 0, -1],
    ]
    let extent = maximum - minimum
    for iz in 0..<dimensions.z {
      for iy in 0..<dimensions.y {
        for ix in 0..<dimensions.x {
          let fraction = SIMD3(
            (Float(ix) + 0.5) / Float(dimensions.x),
            (Float(iy) + 0.5) / Float(dimensions.y),
            (Float(iz) + 0.5) / Float(dimensions.z))
          let point = minimum + extent * fraction
          let offset = ((iz * dimensions.y + iy) * dimensions.x + ix) * 4
          let blocked = openings.map { blockedByAwning(from: point, plane: plane, aperture: $0) }
          for (axis, normal) in axes.enumerated() {
            var visibility: Float = 0
            for (index, aperture) in openings.enumerated() {
              let visible = aperture.opening.diffuseVisibility(at: point, normal: normal)
              let occluded = blocked[index].reduce(Float(0)) {
                $0 + $1.diffuseVisibility(at: point, normal: normal)
              }
              visibility += aperture.transmission * max(0, visible - occluded)
            }
            let encoded = UInt8((min(1, max(0, visibility)) * 255).rounded())
            if axis < 4 { xy[offset + axis] = encoded } else { z[offset + axis - 4] = encoded }
          }
        }
      }
    }
    return Self(minimum: minimum, maximum: maximum, dimensions: dimensions, xy: xy, z: z)
  }

  /// Project the modeled canopy and valance onto the aperture from one probe.
  /// Their cross-sections are unioned in disjoint slices before integration.
  private static func blockedByAwning(
    from point: SIMD3<Float>, plane: Float,
    aperture: Aperture
  ) -> [RectangularLightOpening] {
    func project(_ x: Float, _ y: Float, _ z: Float) -> SIMD2<Float> {
      let t = (point.x - plane) / (point.x - x)
      return [point.z + (z - point.z) * t, point.y + (y - point.y) * t]
    }
    // End points match build-awning-texture.py. The canopy has a shallow
    // sag and the valance has a curved hem between these points.
    let nearLeft = project(9.48, 2.8, 5.5)
    let nearRight = project(9.48, 2.8, 8.5)
    let farLeft = project(7.98, 2.5, 5.5)
    let farRight = project(7.98, 2.5, 8.5)
    let canopy = [nearLeft, nearRight, farRight, farLeft]
    let valance = [
      project(8.005, 2.5, 5.5), project(8.005, 2.5, 8.5),
      project(8.005, 2.38, 8.5), project(8.005, 2.34, 7),
      project(8.005, 2.38, 5.5),
    ]
    func span(_ polygon: [SIMD2<Float>], at x: Float) -> (Float, Float)? {
      var low = Float.infinity
      var high = -Float.infinity
      for i in polygon.indices {
        let a = polygon[i]
        let b = polygon[(i + 1) % polygon.count]
        if x < min(a.x, b.x) || x > max(a.x, b.x) { continue }
        if abs(b.x - a.x) < 0.000001 {
          low = min(low, a.y, b.y)
          high = max(high, a.y, b.y)
        } else {
          let y = a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
          low = min(low, y)
          high = max(high, y)
        }
      }
      return low <= high ? (low, high) : nil
    }
    var result: [RectangularLightOpening] = []
    let slices = 12
    let step = (aperture.right - aperture.left) / Float(slices)
    for i in 0..<slices {
      let left = aperture.left + Float(i) * step
      let right = left + step
      let center = (left + right) / 2
      let spans = [span(canopy, at: center), span(valance, at: center)].compactMap { $0 }
        .map { (max(aperture.bottom, $0.0), min(aperture.top, $0.1)) }
        .filter { $0.1 - $0.0 > 0.00001 }.sorted { $0.0 < $1.0 }
      var merged: [(Float, Float)] = []
      for interval in spans {
        if let last = merged.last, interval.0 <= last.1 {
          merged[merged.count - 1].1 = max(last.1, interval.1)
        } else {
          merged.append(interval)
        }
      }
      for (bottom, top) in merged {
        if let rectangle = RectangularLightOpening(
          center: [plane, (bottom + top) / 2, center],
          halfU: [0, 0, step / 2], halfV: [0, (top - bottom) / 2, 0])
        {
          result.append(rectangle)
        }
      }
    }
    return result
  }
}
