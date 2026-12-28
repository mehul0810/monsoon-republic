import AegisCore
import Foundation
import MonsoonWorld
import simd

/// A frame-by-frame terrain stress route. Only the initial car pose is
/// seeded. Crossings and the reversal are reached using the game controls.
enum RegionalCrossingQA {
  struct Failure: Error { let leg: String }

  static func drive(layout: StreetLayout, sample: (QuarterSession,String,Bool) throws -> Void) throws {
    guard layout.footprint == RegionalAtlas.bounds, !RegionalAtlas.rebuilt else { throw Failure(leg:"layout") }
    typealias Point = SIMD2<Float>
    func segment(_ label: String, _ from: Point, _ to: Point, start: Float, end: Float,
                 reverse: Bool = false) throws {
      let axis = (to-from)/(to.x-from.x)
      let heading = atan2(axis.x,-axis.y) + (start > end ? Float.pi : 0)
      var s = QuarterSession(layout)
      s.scene.car = Pose(position:from+axis*(start-from.x),heading:heading)
      s.scene.driving = true
      s.scene.speed = 12
      s.yaw = heading
      func cell(_ p: Point) -> SIMD2<Float> { floor((p-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize) }
      var previous = cell(s.scene.car.position)
      var returning = false, changes = 0
      for frame in 0..<720 {
        let x = s.scene.car.position.x
        if returning {
          if x <= end-8 && s.scene.speed < 0 { break }
        } else if start < end ? x >= end : x <= end {
          guard reverse else { break }
          returning = true
        }
        s.input.key(13,pressed:!returning && s.scene.speed < 12)
        s.input.key(1,pressed:returning)
        s.advance(StreetSimulation.fixedStep)
        let sector = cell(s.scene.car.position), crossing = sector != previous
        if crossing { changes += 1 }
        previous = sector
        try sample(s,returning ? label+"-reverse" : label,crossing)
        guard s.scene.driving, frame < 719 else { throw Failure(leg:label) }
      }
      guard changes == 2 else { throw Failure(leg:label) }
    }

    // Consecutive boundaries on the pass road are 27.7 m apart. The
    // outbound car crosses Z first. On return it crosses X first.
    func knot(_ x: Float) throws -> Point {
      guard let point = RegionalAtlas.road.first(where: { $0.x == x }) else { throw Failure(leg:"atlas") }
      return [point.x,point.z]
    }
    let a = try knot(1390), b = try knot(1670)
    try segment("pass-east",a,b,start:1555,end:1606)
    try segment("pass-west",a,b,start:1621,end:1570)
    try segment("harbour",knot(790),knot(1250),start:1175,end:1202,reverse:true)
  }
}
