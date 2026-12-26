import AegisMetal
import Foundation
import Metal
import MonsoonAssets
import simd

extension QuarterStreetscape {
  /// A sealed residential window. The existing wall, frame, blind and sill
  /// remain real geometry. The pane carries distances in metres to its room.
  mutating func apartmentPane(center: V3, outward: V3, width: Float, height: Float, sill: Float,
                              bay: Float, storey: Float, building: Int, floor: Int, column: Int,
                              returnElevation: Bool = false) {
    let right = simd_cross(V3(0, 1, 0), outward)
    let origin = center - V3(0, sill + height / 2, 0)
    // Mix the address once while building the mesh. Keep independent bits for
    // furnishing, orientation, curtain and lamp so an entire floor cannot
    // inherit the same lamp choice from a repeating column pattern.
    var seed = UInt32(building) &* 0x9e3779b9 ^ UInt32(floor) &* 0x85ebca6b ^ UInt32(column) &* 0xc2b2ae35
    seed = (seed ^ (seed >> 16)) &* 0x7feb352d
    seed = (seed ^ (seed >> 15)) &* 0x846ca68b
    seed ^= seed >> 16
    let lamp: UInt32 = (seed >> 16).isMultiple(of: 3) ? 0x8000 : 0
    // Bit 16 specifically identifies a lane-facing return pane. It is
    // separate from the existing room, curtain, orientation and lamp bits.
    let style = (seed & 0x7fff) | lamp | (returnElevation ? 0x10000 : 0)
    let room = V4(max(width + 0.25, bay - 0.12), storey - 0.14,
                  3.55 + Float((seed >> 20) % 6) * 0.22, Float(style))
    let halfWidth = width / 2
    func vertex(_ x: Float, _ y: Float) -> QuarterVertex {
      var v = QuarterVertex(origin + right * x + V3(0, y, 0), outward, [x, y], .zero)
      v.tint = room
      return v
    }
    let bl = vertex(-halfWidth, sill), br = vertex(halfWidth, sill)
    let tl = vertex(-halfWidth, sill + height), tr = vertex(halfWidth, sill + height)
    batches[.apartmentWindow, default: []] += [bl, br, tr, bl, tr, tl]
  }
}

enum ApartmentRoomMaps {
  static let side = 256, count = 2

  static func load(queue: any MTLCommandQueue, needed: Bool = true) throws -> any MTLTexture {
    if !needed {
      return try CubeArrayTexture.make(queue: queue, side: 1, cubes: 1,
                                       rgba: Data(repeating: 0, count: 24), encoding: .sRGB).texture
    }
    let url = try DistrictDecoration.quarterResource("varsha-apartment-rooms", extension: "rgba")
    let byteCount = count * 6 * side * side * 4
    guard let bytes = try readExactDistrictBytes(from: url, expected: byteCount) else {
      throw QuarterDrawError.resource
    }
    return try CubeArrayTexture.make(queue: queue, side: side, cubes: count, rgba: bytes, encoding: .sRGB).texture
  }
}
