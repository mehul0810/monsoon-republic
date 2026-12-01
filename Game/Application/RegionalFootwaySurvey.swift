import AegisCore
import Foundation
import MonsoonWorld
import simd

extension RegionalSurvey {
  /// Seed the first path point; all subsequent movement uses normal walking
  /// controls and the regular collision checks. This is independent of the
  /// continuous harbour-to-pass drive and its timings.
  static func walkFootways(_ layout: StreetLayout,
    sample: (QuarterSession, String) throws -> Void) throws {
    for route in RegionalFootways.routes {
      guard let start = route.points.first, route.points.count >= 2 else {
        throw Interrupted(description: "invalid footway \(route.name)")
      }
      var visitor = QuarterSession(layout)
      visitor.scene.player.position = start
      let initial = route.points[1] - start
      visitor.yaw = atan2(initial.x, -initial.y)
      visitor.facing = visitor.yaw
      visitor.pitch = 0.10
      visitor.daylightSeconds = 0
      visitor.weather = QuarterWeather()
      let label = "footway-" + route.name.lowercased().replacingOccurrences(of: " ", with: "-")
      try sample(visitor, label + "-start")
      for target in route.points.dropFirst() {
        visitor.input.key(13, pressed: true)
        for _ in 0..<5000 {
          let delta = target - visitor.scene.player.position
          if simd_length(delta) < 0.13 { break }
          let heading = atan2(delta.x, -delta.y)
          visitor.look(dx: atan2(sin(heading - visitor.yaw), cos(heading - visitor.yaw)) / 0.0028, dy: 0)
          visitor.advance(StreetSimulation.fixedStep)
        }
        visitor.input.key(13, pressed: false)
        guard simd_distance(visitor.scene.player.position, target) < 0.18 else {
          throw Interrupted(description: "footway \(route.name) blocked at \(visitor.scene.player.position)")
        }
      }
      try sample(visitor, label + "-frontage")
    }
  }
}
