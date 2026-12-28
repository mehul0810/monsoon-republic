import AegisCore
import Foundation
import MonsoonWorld
import simd

/// Regional play shares the fixed-step contact model with the opt-in shop study.
struct TeaStudy {
  static let enabled = ProcessInfo.processInfo.environment["MR_TEA_REALISM"] == "1"
  static let capture = ProcessInfo.processInfo.environment["MR_TEA_BENCHMARK"] == "1"
  private var steps = SurfaceStep(seed: 73)
  var trail: SurfaceTransfer { steps.trail }
  private(set) var latest: SurfaceStep.Cue?
  private var age: Float = 0
  private(set) var attention = DampedResponse3()
  private var previous: [Float?] = [nil, nil]
  private(set) var heat: Float = 0

  mutating func silenceContact() {
    latest = nil
    previous = [nil, nil]
  }

  mutating func advance(_ dt: Float, weather: QuarterWeather, left: QuarterFootPlant?,
                        right: QuarterFootPlant?, player: SIMD2<Float>, resident: TeaResident,
                        dispensing: Bool, present: Bool, landed: Bool = false, heading: Float = 0,
                        region: StreetLayout? = nil) {
    guard steps.advance(seconds: dt) else { return }
    age += dt
    if age > 0.12 { latest = nil }
    if landed { strike(player,heading,weather,.land,1,region) }
    for (leg, plant) in [left, right].enumerated() {
      defer { previous[leg] = plant?.gait.cycle }
      guard let plant, previous[leg] != plant.gait.cycle else { continue }
      // Offset the support root along the local right vector. Keep the
      // local marks independent of camera motion and render frequency.
      let h = plant.root.heading
      let p = plant.root.position + SIMD2(cos(h),sin(h)) * (leg == 0 ? -0.096 : 0.096)
      let pace = min(2,max(0,plant.gait.pace))
      if !landed { strike(p,h,weather,pace > 0.5 ? .run : .walk,0.45 + 0.22*pace,region) }
    }
    guard region == nil || Self.enabled else { return }
    heat = dispensing ? 1 : heat * exp(-dt / 18)
    let d = player - resident.position
    let lateral = simd_dot(d, SIMD2(cos(resident.heading),sin(resident.heading)))
    let forward = simd_dot(d, SIMD2(sin(resident.heading),-cos(resident.heading)))
    let watching = present && forward > 0.15 && simd_length(d) < 3.2 && resident.seated < 0.05
    let turn = watching ? max(-0.48, min(0.48, atan2(lateral,forward))) : 0
    attention.advance(toward: [turn,0,0], angularFrequency: 12, seconds: dt)
  }

  private mutating func strike(_ p: SIMD2<Float>, _ heading: Float, _ weather: QuarterWeather,
                               _ action: SurfaceStep.Action, _ force: Float, _ region: StreetLayout?) {
    let floor: Bool
    if let region {
      floor = PhotoCastPreview.sheltered(p, layout: region)
    } else if p.x > 5, p.x < 22, p.y > 0, p.y < 11 {
      floor = p.x >= 9.5
    } else if RegionalAtlas.CoastMarket.showcase, abs(p.x-1172.5) < 12, abs(p.y-279) < 10 {
      floor = RegionalAtlas.CoastMarket.floor(at:p) != nil
    } else { return }
    // Use the mineral fallback until terrain supplies per-contact materials.
    let wet: Float = floor ? 0 : weather.wetness
    if let cue = steps.contact(id:(steps.lastID ?? 0) &+ 1,grounded:true,at:p,heading:heading,
                               material:.stone,wetness:wet,force:force,footwear:.hard,
                               action:action,optionalVoice:action == .run) {
      latest = cue
      age = 0
    }
  }

  func apply(to u: inout PlayUniform, player: SIMD2<Float>, resident: SIMD2<Float>, staffPresent: Bool) {
    // x distinguishes the empty shop (1) from a staffed shop (2).
    u.teaStudy = [staffPresent ? 2 : 1, heat, 0, 0]
    u.teaPeople = [player.x,player.y,resident.x,resident.y]
    applyTracks(to: &u)
  }

  /// The same fixed-step contacts feed footstep audio and transfer onto a dry floor.
  /// Packing marks alone must not select the study's staff, heat or lighting.
  func applyTracks(to u: inout PlayUniform) {
    u.teaStudy.w = Float(min(8,trail.marks.count))
    // An empty trail has inverted bounds, so even the origin is rejected.
    guard !trail.marks.isEmpty else { u.teaTrackBounds = [1,1,-1,-1]; return }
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
