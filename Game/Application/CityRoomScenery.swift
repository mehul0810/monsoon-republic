import MonsoonWorld

extension QuarterStreetscape {
  /// Build just one room's furniture. The player renderer chooses which rooms
  /// to keep resident and draw; this is not merged into the city-wide mesh.
  static func cityRoom(_ room: CityInteriors.Room) -> QuarterStreetscape {
    var result = QuarterStreetscape()
    let use = room.lotIndex.map { CityPlan.lots[$0].use } ?? .flats
    for (index, bounds) in room.furniture.enumerated() {
      let low = bounds.lower, high = bounds.upper
      let center = (low + high) / 2, size = high - low
      if index >= room.partitionStart {
        // These wall volumes are also shared player/NPC collision bounds.
        result.wall(bounds, 0.038, 2.78, .plaster, [0.61, 0.55, 0.46])
        continue
      }
      let color: V3
      switch use {
      case .flats: color = index == 0 ? [0.33, 0.24, 0.17] : [0.44, 0.30, 0.20]
      case .bazaar: color = [0.43, 0.26, 0.14]
      case .school, .civic: color = [0.33, 0.30, 0.25]
      case .mill, .depot, .emergency: color = [0.28, 0.30, 0.28]
      case .recreation: color = [0.30, 0.37, 0.31]
      }
      if index == 1 {
        // A shallow stocked shelf, with every part inside the shared footprint.
        let wood: V3 = [0.31, 0.22, 0.15]
        for sign: Float in [-1, 1] {
          result.box([center.x + sign * (size.x / 2 - 0.06), 0.84, center.y],
                     [0.12, 1.60, size.y], .wood, wood)
        }
        let stock: [V3] = room.kind == .health
          ? [[0.72, 0.72, 0.59], [0.43, 0.64, 0.56]]
          : [[0.57, 0.31, 0.16], [0.41, 0.49, 0.31]]
        for shelf in 0..<3 {
          let y = 0.30 + Float(shelf) * 0.49
          result.box([center.x, y, center.y], [size.x, 0.07, size.y], .wood, wood)
          for item in 0..<2 {
            let x = center.x + (Float(item) - 0.5) * size.x * 0.38
            result.box([x, y + 0.14, center.y], [size.x * 0.19, 0.20, size.y * 0.42],
                       .painted, stock[(shelf + item) % stock.count])
          }
        }
        continue
      }
      if room.kind == .home && index == 3 {
        result.box([center.x, 0.49, center.y], [size.x, 0.09, size.y], .wood, color)
        for sx: Float in [-1, 1] { for sz: Float in [-1, 1] {
          result.box([center.x + sx * (size.x / 2 - 0.06), 0.26, center.y + sz * (size.y / 2 - 0.06)],
                     [0.09, 0.46, 0.09], .wood, color)
        }}
        result.box([center.x, 0.86, low.y + 0.05], [size.x, 0.74, 0.10], .wood, color)
        continue
      }
      if room.kind == .home && index == 2 {
        let top: Float = 0.76
        result.box([center.x, top, center.y], [size.x, 0.10, size.y], .wood, [0.44, 0.29, 0.18])
        for sx: Float in [-1, 1] { for sz: Float in [-1, 1] {
          result.box([center.x + sx * (size.x / 2 - 0.07), top / 2, center.y + sz * (size.y / 2 - 0.07)],
                     [0.10, top, 0.10], .wood, [0.29, 0.20, 0.14])
        }}
        continue
      }
      let height: Float = index == 2 && (room.kind == .shop || room.kind == .health)
        ? 0.96 : (use == .flats && index == 0 ? 0.43 : 0.78)
      result.box([center.x, height / 2 + 0.038, center.y], [size.x, height, size.y], .wood, color)
      if use == .flats && index == 0 {
        result.box([center.x, height + 0.08, center.y], [size.x * 0.92, 0.09, size.y * 0.92],
                   .wood, [0.66, 0.57, 0.44])
        result.box([center.x, height + 0.16, low.y + size.y * 0.22], [size.x * 0.45, 0.10, size.y * 0.26],
                   .wood, [0.82, 0.77, 0.65])
      } else {
        result.box([center.x, height + 0.07, center.y], [size.x, 0.07, size.y],
                   .wood, color * 1.15)
      }
    }
    if let back = room.furniture.last {
      // Small locally authored wall pictures/menu panels face into the compact
      // room. They sit on the partition, never on or beyond the exterior shell.
      let center = (back.lower + back.upper) / 2
      let xFacing = room.interior.facing == .highX
      for offset: Float in [-1.25, 1.25] {
        func panel(_ y: Float, _ width: Float, _ height: Float, _ depth: Float, _ color: V3) {
          if xFacing {
            result.box([back.upper.x + depth, y, center.y + offset], [0.018, height, width], .painted, color)
          } else {
            result.box([center.x + offset, y, back.upper.y + depth], [width, height, 0.018], .painted, color)
          }
        }
        panel(1.78, 1.05, 0.70, 0.015, [0.22, 0.15, 0.10])
        panel(1.78, 0.91, 0.56, 0.027, room.kind == .home ? [0.51, 0.61, 0.57] : [0.58, 0.54, 0.43])
        panel(1.68, 0.85, 0.16, 0.039, room.kind == .home ? [0.27, 0.41, 0.29] : [0.32, 0.27, 0.19])
      }
    }
    if room.kind == .home && room.furniture.count > 2 {
      let table = room.furniture[2]
      let center = (table.lower + table.upper) / 2
      // Flush woven mat gives the family area a readable, grounded center.
      result.box([center.x, 0.048, center.y], [3.6, 0.014, 3.6], .wood, [0.33, 0.24, 0.16])
    }
    if room.id == PatilWindow.address { result.patilHomeDetails(room) }
    result.addRoomFixture(at: room.aisle)
    return result
  }
}
