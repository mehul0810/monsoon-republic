import AegisCore
import MonsoonWorld
import simd

/// Opt-in regional-house capture. Only the initial footway position is seeded;
/// every approach and threshold crossing uses the normal fixed-step controller.
enum RegionalHomeSurvey {
  static func run(_ layout: StreetLayout,
                  sample: (QuarterSession, String) throws -> Void) throws {
    let studies = [
      ("western", "regional.western.courtyard-06", "Western home 6"),
      ("sangam", "regional.sangam.courtyard-03", "Sangam courtyard 03"),
      ("foothill", "regional.foothill.hut-03", "Foothill home 3"),
    ]
    for (label, id, routeName) in studies {
      guard let home = RegionalHomes.homes.first(where: { $0.id == id }),
            let route = RegionalFootways.routes.first(where: { $0.name == routeName }),
            let start = route.points.first, route.points.last == home.outside else {
        throw RegionalSurvey.Interrupted(description: "missing regional home route \(id)")
      }
      var visitor = QuarterSession(layout)
      visitor.scene.player.position = start
      visitor.daylightSeconds = 0
      visitor.weather = QuarterWeather()
      visitor.pitch = 0.12
      func walk(to target: SIMD2<Float>) throws {
        visitor.input.key(13, pressed: true)
        for _ in 0..<1800 {
          let delta = target - visitor.scene.player.position
          if simd_length(delta) < 0.12 { break }
          let heading = atan2(delta.x, -delta.y)
          visitor.look(dx: atan2(sin(heading - visitor.yaw), cos(heading - visitor.yaw)) / 0.0028, dy: 0)
          visitor.advance(StreetSimulation.fixedStep)
        }
        visitor.input.key(13, pressed: false)
        guard simd_distance(visitor.scene.player.position, target) < 0.20 else {
          throw RegionalSurvey.Interrupted(description: "regional home \(id) blocked at \(visitor.scene.player.position) toward \(target)")
        }
      }
      for point in route.points.dropFirst() { try walk(to: point) }
      let direction: Float = home.interior.facingNegativeX ? 1 : -1
      let inward = SIMD2<Float>(direction, 0)
      func aim(_ offset: Float) {
        let heading = atan2(inward.x, -inward.y) + offset
        visitor.look(dx: atan2(sin(heading - visitor.yaw), cos(heading - visitor.yaw)) / 0.0028,
                     dy: (0.12 - visitor.pitch) / 0.0025)
      }
      aim(0.18)
      try sample(visitor, "regional-home-\(label)-approach")
      try walk(to: home.entry)
      guard home.interior.bounds.contains(visitor.scene.player.position) else {
        throw RegionalSurvey.Interrupted(description: "regional home \(id) threshold not crossed")
      }
      aim(0.22)
      try sample(visitor, "regional-home-\(label)-threshold")
      try walk(to: home.aisle)
      // Move beyond the door while staying clear of the four family anchors.
      // Use the ordinary camera zoom so its eye also clears the near wall.
      try walk(to: home.aisle + inward * 0.48)
      visitor.zoom(8)
      aim(-0.30)
      try sample(visitor, "regional-home-\(label)-interior")
    }
  }
}
