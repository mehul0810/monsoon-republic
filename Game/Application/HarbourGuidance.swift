import AegisCore
import MonsoonMissions
import MonsoonWorld
import simd

/// The crane overhangs the raised edge. Leave room for both a walker
/// and a turn on the inland side, even when the bow is released first.
enum QuayApproach {
  private static let crane = RegionalAtlas.sites.first {
    $0.kind == .crane && $0.center.x > HarbourRun.Line.stern.bollard.x
      && $0.center.x < HarbourRun.Line.bow.bollard.x
  }?.bounds

  static func turn(from p: SIMD2<Float>, to line: HarbourRun.Line) -> SIMD2<Float>? {
    guard let crane else { return nil }
    let target = line.bollard - [0,0.96]
    func clear(_ end: SIMD2<Float>) -> Bool {
      FollowCamera.clearDistance(from:p,toward:end,blockers:[crane],padding:0.6)
        >= simd_distance(p,end)-0.001
    }
    if clear(target) { return nil }
    let west = crane.lower - [1.5,2]
    let east = SIMD2(crane.upper.x + 1.5,west.y)
    let far = line == .bow ? east : west
    return clear(far) ? far : (line == .bow ? west : east)
  }
}

extension QuarterSession {
  var harbourStop: TravelDestination? {
    guard harbourRun.stage == .delivering && scene.driving else { return nil }
    return TravelDestination.region.first { $0.id == "stop/Sagar Harbour" }
  }

  func prioritizesQuay(over destination: TravelDestination?) -> Bool {
    guard !scene.driving && destination?.id == "stop/Sagar Harbour" else { return false }
    return harbourRun.working || harbourRun.stage == .departing
      || (harbourRun.stage == .delivering && regionalLife.local.contains { $0.index == 0 })
  }

  var harbourTitle: String? {
    switch harbourRun.stage {
    case .available: return nil
    case .delivering:
      if let trade = chaiExchange, trade.interrupted == nil { return "Hold still while Idris takes the flask" }
      let near = simd_distance_squared(scene.controlledPose.position, RegionalResident.roster[0].start) < 90 * 90
      if near { return scene.driving ? "Park by the quay and find Idris" : "Give the chai to Idris, the harbour rigger" }
      return scene.driving ? "The Last Launch · Take the chai to Sagar Harbour" : "The Last Launch · Take the chai to the hatchback"
    case .moored: return "Cast off both lines · Face a bollard on the quay"
    case .bowOnly: return "Release the bow line at the east bollard"
    case .sternOnly: return "Release the stern line at the west bollard"
    case .departing: return "Lines clear · The launch is under way"
    case .complete: return harbourRun.elapsed < 20 ? "The Last Launch complete · Explore or press R to replay" : nil
    }
  }

  var harbourAction: String? {
    guard let reach = lineApproach else { return nil }
    let line = reach.line
    guard reach.facing else { return "Turn to face the \(line.name) bollard" }
    if harbourRun.handling == line {
      return "Casting off the \(line.name) line · \(Int(harbourRun.progress * 100))% · Keep holding F"
    }
    return "Hold F · Release the \(line.name) line"
  }

  /// Use camera-relative guidance for short, changing targets that cannot be
  /// pinned to a fixed road stop. These are bearings, never walkable paths.
  var harbourBearing: String? {
    let at = scene.controlledPose.position
    func bearing(_ label: String, to point: SIMD2<Float>) -> String {
      let delta = point - at
      let angle = atan2(delta.x,-delta.y) - yaw
      let turn = atan2(sin(angle),cos(angle))
      let direction = abs(turn) < 0.28 ? "ahead" : abs(turn) > 2.6 ? "behind" : turn > 0 ? "right" : "left"
      return "\(label) · \(DrivingDirections.distance(simd_length(delta))) · \(direction)"
    }
    switch harbourRun.stage {
    case .available: return nil
    case .delivering:
      if let rigger = regionalLife.local.first(where: { $0.index == 0 }) {
        return bearing("Idris", to: rigger.pose.position)
      }
      if scene.driving {
        return bearing("Sagar Harbour", to: RegionalAtlas.stops[0].point) + " · Find the road"
      }
      if let room = layout.interiors[DistrictLayout.bootstrapRoomIndex], room.bounds.contains(at) {
        return bearing("Shop door", to: (room.doorway.lower + room.doorway.upper) / 2)
      }
      return bearing("Hatchback", to: scene.car.position)
    case .moored, .bowOnly, .sternOnly:
      guard let line = HarbourRun.Line.allCases.filter({ harbourRun.attached($0) }).min(by: {
        simd_distance_squared(at,$0.bollard) < simd_distance_squared(at,$1.bollard)
      }) else { return nil }
      if let corner = QuayApproach.turn(from:at,to:line) {
        return bearing("Go around the crane",to:corner)
      }
      return bearing(line == .stern ? "Stern bollard" : "Bow bollard", to: line.bollard)
    case .departing: return bearing("Passenger launch", to: harbourRun.launch.center)
    case .complete: return nil
    }
  }
}
