import AegisCore
import MonsoonWorld
import simd

/// One authored window. The wall keeps its full collision footprint so the
/// player can look through the glass without crossing the sill.
enum PatilWindow {
  static let address = "city.north-terraces"
  static let bottom: Float = 0.98
  static let top: Float = 2.48
  static let halfWidth: Float = 0.86
  static let room = CityInteriors.rooms.first { $0.id == address }!
  static let center = SIMD2(room.entry.x + 2.32, room.interior.bounds.upper.y)
  static let fixture = SIMD2(center.x, center.y - StreetInterior.wallThickness)
  static let interactionPoint = fixture - [0, 0.80]

  static func reachable(from point: SIMD2<Float>, facing direction: SIMD2<Float>) -> Bool {
    let delta = fixture - point
    let distance = simd_length_squared(delta)
    return room.interior.bounds.contains(point,margin:-0.28) && point.y <= fixture.y - 0.29 && distance <= 1.45 * 1.45 &&
      simd_dot(delta, direction) >= 0.55 * sqrt(distance)
  }

  static func wallPieces(for wall: Bounds, height: Float) -> [(Bounds, Float, Float)]? {
    let low = center.x - halfWidth, high = center.x + halfWidth
    guard wall.upper.y == center.y, wall.lower.x < low, wall.upper.x > high else { return nil }
    let opening = Bounds([low, wall.lower.y], [high, wall.upper.y])
    return [
      (Bounds(wall.lower, [low, wall.upper.y]), 0, height),
      (Bounds([high, wall.lower.y], wall.upper), 0, height),
      (opening, 0, bottom),
      (opening, top, height),
    ]
  }

  static var blindMesh: QuarterStreetscape {
    var kit = QuarterStreetscape()
    // Unit height is scaled around the head rail by the controller.
    kit.box([0,-0.5,0], [halfWidth * 1.97,1,0.04], .wovenBamboo, [0.47,0.32,0.18])
    return kit
  }
}

extension QuarterStreetscape {
  mutating func patilWindow() {
    let x = PatilWindow.center.x, z = PatilWindow.center.y - 0.17
    let low = PatilWindow.bottom, high = PatilWindow.top
    let half = PatilWindow.halfWidth
    let trim: V3 = [0.09,0.18,0.16]
    for dx in [-half+0.031, 0, half-0.031] {
      box([x+dx,(low+high)/2,z], [0.062,high-low,0.085], .painted, trim)
    }
    for y in [low+0.04, low+0.39, high-0.04] {
      box([x,y,z], [2*half,0.068,0.095], .painted, trim)
    }
    box([x,low-0.015,z], [2*half+0.18,0.055,0.37], .castConcrete, [0.46,0.45,0.40])
    box([x,high-0.02,z-0.112], [2*half,0.085,0.079], .wood, [0.25,0.16,0.085])
    quad([x-half,low,z],[x+half,low,z],[x+half,high,z],[x-half,high,z],
         .displayGlass,[0.8,0.9,0.83])
  }

  mutating func patilHomeDetails(_ room: CityInteriors.Room) {
    let tableBounds = room.furniture[2]
    let back = room.furniture[room.partitionStart+2]
    let depth = room.entry.y - back.upper.y
    let floor = (room.entry.y+back.upper.y)/2
    box([room.entry.x,0.041,floor], [7.55,0.007,depth+0.48], .shopFloor, [0.48,0.35,0.27])
    let bed = room.furniture[0]
    let c = (bed.lower+bed.upper)/2, size = bed.upper-bed.lower
    let cloth: V3 = [0.23,0.40,0.37]
    let teak: V3 = [0.36,0.24,0.15]
    box([c.x,0.61,bed.lower.y+0.04], [size.x,0.81,0.08], .wood, teak)
    box([c.x,1.03,bed.lower.y+0.04], [size.x+0.036,0.05,0.10], .wood, teak*1.10)
    // These bands sit against the wall and need only the exposed face.
    let z = back.upper.y+0.015, left = room.entry.x-3.75, right = room.entry.x+3.75
    let tile: V3 = [0.37,0.26,0.19]
    quad([left,0.042,z],[right,0.042,z],[right,0.15,z],[left,0.15,z],.glazedTile,tile)
    for index in room.partitionStart..<room.partitionStart+2 {
      let partition = room.furniture[index]
      let left = index == room.partitionStart
      let x = left ? partition.upper.x+0.015 : partition.lower.x-0.015
      let a = left ? partition.upper.y : partition.lower.y
      let b = left ? partition.lower.y : partition.upper.y
      quad([x,0.042,a],[x,0.042,b],[x,0.15,b],[x,0.15,a],.glazedTile,tile)
    }
    box([c.x,0.583,c.y+size.y*0.17], [size.x*0.95,0.044,size.y*0.63], .wovenBamboo, cloth)
    for side: Float in [-1,1] {
      box([c.x+side*size.x*0.48,0.51,c.y+size.y*0.17], [0.036,0.14,size.y*0.63], .wovenBamboo, cloth*0.84)
    }
    let table = (tableBounds.lower+tableBounds.upper)/2
    // A shallow ceramic dish, steel tumbler and folded cloth sit on the
    // table, inside its existing collider rather than in the walking aisle.
    box([table.x-0.13,0.821,table.y-0.14], [0.31,0.022,0.28], .wovenBamboo, [0.56,0.43,0.25])
    tableware(center:[table.x-0.13,0.851,table.y-0.14],radius:0.104,height:0.038,finish:.glazedTile,color:[0.67,0.64,0.49])
    tableware(center:[table.x+0.19,0.864,table.y+0.12],radius:0.037,height:0.10,finish:.metal,color:[0.52,0.53,0.48])
  }

  private mutating func tableware(center c: V3, radius: Float, height: Float, finish: Finish, color: V3) {
    for i in 0..<10 {
      let a = Float(i) * .pi / 5, b = Float(i+1) * .pi / 5
      let p = V3(c.x+radius*cos(a),c.y-height/2,c.z+radius*sin(a))
      let q = V3(c.x+radius*cos(b),c.y-height/2,c.z+radius*sin(b))
      let up = V3(0,height,0)
      quad(p,p+up,q+up,q,finish,color)
      for v in [p+up,V3(c.x,c.y+height/2,c.z),q+up] {
        batches[finish,default:[]].append(QuarterVertex(v,[0,1,0],[v.x,v.z],color*0.91))
      }
    }
  }
}
