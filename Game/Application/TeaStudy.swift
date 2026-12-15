import AegisCore
import Foundation
import simd

/// Opt in before launch. Both the native session and replay use the same simulation steps.
struct TeaStudy {
  static let enabled = ProcessInfo.processInfo.environment["MR_TEA_REALISM"] == "1"
  static let capture = ProcessInfo.processInfo.environment["MR_TEA_BENCHMARK"] == "1"
  private(set) var trail = SurfaceTransfer()
  private(set) var attention = DampedResponse3()
  private var previous: [Float?] = [nil, nil]
  private(set) var heat: Float = 0

  mutating func advance(_ dt: Float, weather: QuarterWeather, left: QuarterFootPlant?,
                        right: QuarterFootPlant?, player: SIMD2<Float>, resident: TeaResident,
                        dispensing: Bool, present: Bool) {
    trail.advance(seconds: dt)
    heat = dispensing ? 1 : heat * exp(-dt / 18)
    for (leg, plant) in [left, right].enumerated() {
      defer { previous[leg] = plant?.gait.cycle }
      guard let plant, previous[leg] != plant.gait.cycle else { continue }
      // Offset the support root along the local right vector. Keep the
      // local marks independent of camera motion and render frequency.
      let h = plant.root.heading
      let p = plant.root.position + SIMD2(cos(h),sin(h)) * (leg == 0 ? -0.096 : 0.096)
      guard p.x > 5, p.x < 22, p.y > 0, p.y < 11 else { continue }
      trail.touch(at: p, heading: h, wetness: p.x < 9.5 ? weather.wetness : 0)
    }
    let d = player - resident.position
    let lateral = simd_dot(d, SIMD2(cos(resident.heading),sin(resident.heading)))
    let forward = simd_dot(d, SIMD2(sin(resident.heading),-cos(resident.heading)))
    let watching = present && forward > 0.15 && simd_length(d) < 3.2 && resident.seated < 0.05
    let turn = watching ? max(-0.48, min(0.48, atan2(lateral,forward))) : 0
    attention.advance(toward: [turn,0,0], angularFrequency: 12, seconds: dt)
  }

  func apply(to u: inout PlayUniform, player: SIMD2<Float>, resident: SIMD2<Float>, staffPresent: Bool) {
    // x distinguishes the empty shop (1) from a staffed shop (2).
    u.teaStudy = [staffPresent ? 2 : 1, heat, 0, Float(min(8,trail.marks.count))]
    u.teaPeople = [player.x,player.y,resident.x,resident.y]
    var low = SIMD2<Float>(repeating: .greatestFiniteMagnitude)
    var high = -low
    for (index, mark) in trail.marks.prefix(8).enumerated() {
      low = simd_min(low, mark.center)
      high = simd_max(high, mark.center)
      let data = SIMD4(mark.center.x,mark.center.y,mark.heading,mark.strength)
      if index < 4 { u.teaTracksA[index] = data } else { u.teaTracksB[index-4] = data }
    }
    // Both heel and forefoot stay within 15 cm at any orientation.
    u.teaTrackBounds = [low.x-0.15,low.y-0.15,high.x+0.15,high.y+0.15]
  }
}
