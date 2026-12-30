import AegisPhysics
import AegisCore
import MonsoonWorld
import MonsoonMissions
import Foundation
import simd

struct QuarterInput {
  private var held = Set<UInt16>()
  private var suppressed = Set<UInt16>()
  var jump = false
  var stretch = false
  var stationaryRequest: BungalowStationaryPose.Kind?
  var interact = false
  var changeView = false
  var reset = false
  var shift = false
  var option = false
  var control = false
  // Update on input events so a release and re-press between ticks still counts.
  var gazeFollowsTravel = false

  mutating func key(_ code: UInt16, pressed: Bool, repeated: Bool = false) {
    let previousAxes = axes
    if !pressed {
      held.remove(code)
      suppressed.remove(code)
    } else if !repeated, !suppressed.contains(code), held.insert(code).inserted {
      if code == 49 { jump = true }
      if code == 38 { stretch = true }
      if let pose = BungalowStationaryPose.Kind.allCases.first(where:{ $0.key == code }) { stationaryRequest = pose }
      if code == 9 { changeView = true }
      if code == 14 { interact = true }
      if code == 15 { reset = true }
    }
    let nextAxes = axes
    if nextAxes != .zero && nextAxes != previousAxes { gazeFollowsTravel = true }
  }
  mutating func clear(keepingModifiers: Bool = false) {
    gazeFollowsTravel = false
    jump = false
    stretch = false
    stationaryRequest = nil
    suppressed.formUnion(held)
    held.removeAll()
    interact = false
    changeView = false
    reset = false
    if !keepingModifiers {
      shift = false
      option = false
      control = false
    }
  }
  // A fresh keyDown after focus returns is authoritative even if keyUp occurred in another app.
  mutating func loseFocus() { self = QuarterInput() }
  private func down(_ keys: UInt16...) -> Float { keys.contains(where: held.contains) ? 1 : 0 }
  var axes: SIMD2<Float> { [down(2, 124) - down(0, 123), down(13, 126) - down(1, 125)] }
  var jog: Bool { held.contains(37) }  // L, bungalow pace modifier
  var serveTea: Bool { held.contains(3) }  // F
  var counterView: Bool { held.contains(5) }  // G
  var phone: Bool { held.contains(35) }  // P
  mutating func cancelPhone() {
    if held.remove(35) != nil { suppressed.insert(35) }
  }
  var turn: Float { down(7) - down(12) }
  var squat: Bool { held.contains(6) }  // Z
  var crouch: Bool { control || held.contains(8) }
}

struct DriverTransfer {
  let entering: Bool
  let outside: SIMD2<Float>
  let heading: Float
  var entry: DriverEntry? = nil
  var progress: Float = 0
}

enum QuarterExpression {
  /// Closedness of the painted upper lid. Each blink closes faster than it opens.
  static func eyelid(at seconds: Float) -> Float {
    let phase = seconds.truncatingRemainder(dividingBy: 13)
    for start: Float in [2.34, 6.42, 10.9] {
      let t = phase - start
      if t >= 0 && t < 0.20 {
        let fraction = t < 0.075 ? t / 0.075 : (0.20 - t) / 0.125
        return fraction * fraction * (3 - 2 * fraction)
      }
    }
    return 0
  }
}

/// Eyes lead the slower neck during a reply. Only the residual rotation
/// belongs to the eyeballs, since skinning already includes the head pose.
struct GreetingEyes {
  private var acting: PortraitActing?
  private(set) var fixation: V3?
  private var weight: Float { min(Float(tick) / 4, Float(release) / 8) }

  // Bind-space pivots sit on opposite sides of the face. Aim both
  // optical axes at one AEGIS fixation point, easing convergence too.
  func rotation(offset: V3, axis: V3) -> simd_quatf {
    let rest = simd_quatf(angle: 0, axis: [0,1,0])
    guard let fixation else { return rest }
    let look = simd_quatf(from: axis, to: simd_normalize(fixation - offset))
    return simd_slerp(rest,look,weight)
  }

  private var tick: UInt64 = 0
  private var release = 0
  private(set) var angles = SIMD2<Float>.zero

  mutating func advance(_ speaker: SIMD2<Float>?, distance: Float, actorID: UInt64) {
    if speaker != nil { release = 8 }
    else if release > 0 { release -= 1 }
    else { return }
    if release == 0 { self = GreetingEyes(); return }
    if acting == nil {
      acting = PortraitActing(actorID: actorID, ticksPerSecond: 60, blinks: .authored, gazeResponse: .eased)
    }
    // Quarter pitch is positive down, AEGIS portrait pitch is positive up.
    let aim = (speaker ?? .zero) * SIMD2<Float>(1,-1)
    let range = SIMD2<Float>(0.44,0.30)
    let limit = SIMD2<Float>(0.16,0.09)
    let key = FacialPerformance.Expression(tick: 0, gaze: simd_clamp(aim,-limit,limit) / range)
    guard let pose = FacialPerformance(expressions: [key], visemes: [], maximumKeys: 1)?.sample(at: 0),
          let frame = acting?.advance(tick: tick, authored: pose, focusMetres: max(0.65,distance),
                                      speaking: false, illumination: 0.5) else {
      self = GreetingEyes()
      return
    }
    tick += 1
    let bounded = simd_clamp(frame.expression.sample.gaze * range,-limit,limit)
    angles = bounded * SIMD2<Float>(1,-1) * weight
    let point = frame.expression.fixation
    // Reconstruct only when the engine's micro-saccade exceeds the rig limit.
    if bounded == frame.expression.sample.gaze * range {
      fixation = point
    } else {
      let yaw = simd_quatf(angle: bounded.x,axis: [0,1,0])
      let pitch = simd_quatf(angle: -bounded.y,axis: [1,0,0])
      fixation = (yaw * pitch).act([0,0,frame.expression.focusMetres])
    }
  }
}

struct QuarterSession {
  let layout: StreetLayout
  let photoCastEnabled: Bool
  // The renderer and streaming grid keep atlas coordinates. Only the player's
  // movement, vehicle footprint and map are constrained to the playable coast.
  let isDenseCoast: Bool
  var playableBounds: Bounds { isDenseCoast ? DenseCoast.bounds : layout.footprint }
  var scene: SceneSnapshot
  var bungalowDoors = BungalowDoors()
  var bungalowNeighbors = BungalowNeighbors()
  var stationaryPose = BungalowStationaryPose()
  var bungalowSolo = BungalowSoloEvening()
  var bungalowCouple = BungalowCoupleEvening()
  var bungalowIntimate = BungalowIntimateEvening()
  var bungalowPhotoRequest: BungalowPhotography.Subject?
  var bungalowPortraitTimer: Float = 0
  var visitShot: BungalowVisitShot?
  private(set) var visitTea = BungalowVisitTea()
  private(set) var bungalowPickup = BungalowPickup()
  var canHandleBook: Bool {
    KavyaBungalow.isLayout(layout) && !bungalowPickup.changing && !bungalowPickup.approaching && visitTea.stage == .idle &&
      bungalowIntimate.scene == nil && bungalowCouple.game == nil && stationaryPose.isNeutral && homeRoutine == nil && homeBasinApproach == nil && visitShot == nil && wardrobeDressing == nil &&
      !scene.driving && transfer == nil && jumpHeight == 0 && crouch < 0.05 && squat < 0.05 &&
      !input.crouch && !input.squat && input.axes == .zero && input.turn == 0 &&
      simd_length_squared(lastWalkVelocity) < 0.0025 &&
      bungalowPickup.reachable(player:scene.player.position, yaw:yaw)
  }

  @discardableResult mutating func handleBook() -> Bool {
    guard canHandleBook else { return false }
    let delta = BungalowPickup.book - BungalowPickup.stance
    facing = atan2(delta.x,-delta.y)
    scene.player.heading = facing
    homePerformance.interrupt()
    bungalowPickup.begin(player:scene.player.position)
    return true
  }
  private var teaServingMark: Pose?
  private var teaReachStart: Float = 0
  private(set) var homePerformance = BungalowCharacterPerformance()
  var homeAppearance = BungalowAppearance()
  var wardrobeDressing: BungalowWardrobeDressing?
  private(set) var hygiene: BungalowHygiene
  var usesKneeHeightClothing: Bool {
    activeHomeAction == .useToilet || activeHomeAction == .emergencyRelief
  }

  /// 0 means worn. At 1, bladder routines leave lower layers at the knees
  /// and showers place the selected layers beside the player.
  func hygieneGarmentProgress(_ layer: BungalowAppearance.Layer) -> Float {
    guard let routine = homeRoutine, routine.action == .useToilet || routine.action == .emergencyRelief || routine.action == .shower else { return 0 }
    let order: [BungalowAppearance.Layer] = routine.action == .shower
      ? [.outerTop, .innerTop, .outerBottom, .innerBottom, .footwear]
      : [.outerBottom, .innerBottom]
    guard let index = order.firstIndex(of: layer) else { return 0 }
    let worn = order.filter { homeAppearance.isVisible($0) }
    guard let rank = worn.firstIndex(of: order[index]), !worn.isEmpty else { return 0 }
    let time = Self.hygieneTransitionProgress(routine) * routine.transitionDuration
    if routine.action == .shower {
      let upper: [BungalowAppearance.Layer] = worn.filter { $0 == .outerTop || $0 == .innerTop }
      let lower: [BungalowAppearance.Layer] = worn.filter { $0 != .outerTop && $0 != .innerTop }
      let isUpper = layer == .outerTop || layer == .innerTop
      let group = isUpper ? upper : lower
      guard let groupRank = group.firstIndex(of:layer) else { return 0 }
      let start: Float = isUpper ? 0.25 : (routine.dressing == .lower ? 0.5 : 1.44)
      let duration: Float = isUpper ? 1.15 : (routine.dressing == .lower ? 1.9 : 2.16)
      let groupProgress = min(1,max(0,(time-start)/duration))
      return min(1,max(0,groupProgress * Float(group.count) - Float(groupRank)))
    }
    let staged = min(1,max(0,(time - 0.5) / 1.9))
    return min(1, max(0, staged * Float(worn.count) - Float(rank)))
  }
  var reliefLayersAtKnees: Bool {
    usesKneeHeightClothing && [BungalowAppearance.Layer.innerBottom, .outerBottom].allSatisfy {
      !homeAppearance.isVisible($0) || hygieneGarmentProgress($0) >= 1
    }
  }

  /// Both garments and body share the same baked entry, hold and reverse.
  var hygieneReliefPlayback: (name: String, time: Float)? {
    guard usesKneeHeightClothing, let routine = homeRoutine, routine.phase != .approach else { return nil }
    return (routine.action == .useToilet ? "reliefSeat" : "reliefSquat",
            Self.hygieneTransitionProgress(routine) * 2.4)
  }

  private static func hygieneTransitionProgress(_ routine: HomeRoutine) -> Float {
    switch routine.phase {
    case .approach: 0
    case .enter: min(1, routine.elapsed / routine.transitionDuration)
    case .active: 1
    case .exit: routine.garmentExitProgress * max(0, 1 - routine.elapsed / routine.exitDuration)
    }
  }

  struct PlacedGarment {
    let layer: BungalowAppearance.Layer
    let position: SIMD2<Float>
    let progress: Float
  }
  var hygienePlacedGarments: [PlacedGarment] {
    guard activeHomeAction == .shower, let drop = homeRoutine?.garmentDrop else { return [] }
    let order: [BungalowAppearance.Layer] = [.outerTop,.innerTop,.outerBottom,.innerBottom,.footwear]
    return order.compactMap { layer in
      let p = hygieneGarmentProgress(layer)
      guard homeAppearance.isVisible(layer), p > 0.82 else { return nil }
      return PlacedGarment(layer:layer,position:drop,progress:min(1,(p-0.82)/0.18))
    }
  }
  /// Clips are optional; the renderer falls back to the existing household pose.
  var hygieneDressingPlayback: (name: String, time: Float)? {
    guard let routine = homeRoutine, routine.action == .shower else { return nil }
    let clip: String
    let duration: Float
    switch routine.dressing {
    case .lower: (clip,duration) = ("dressLower",2.4)
    case .upper: (clip,duration) = ("dressAll",1.4)
    case .all: (clip,duration) = ("dressAll",3.6)
    case nil: return nil
    }
    switch routine.phase {
    case .enter, .exit: return (clip, Self.hygieneTransitionProgress(routine) * duration)
    default: return nil
    }
  }
  var hygieneFluidOutput: Float {
    guard let routine = homeRoutine, (routine.action == .useToilet || routine.action == .emergencyRelief),
          routine.phase == .active, !routine.reliefCompleted else { return 0 }
    return BungalowHygiene.output(for: hygiene.urge)
  }
  var reliefLandingPosition: SIMD2<Float> {
    scene.player.position + SIMD2(sin(facing),-cos(facing))*0.14
  }

  var formingHygienePuddle: BungalowHygiene.Puddle? {
    guard let routine = homeRoutine, routine.action == .emergencyRelief, hygieneFluidOutput > 0,
          routine.reliefElapsed > 0 else { return nil }
    let fraction = min(1,routine.reliefElapsed / BungalowHygiene.reliefSeconds)
    return .init(position:reliefLandingPosition,volume:fraction * hygieneFluidOutput)
  }

  private struct HomeBasinApproach {
    static let stance = SIMD2<Float>(53.45, 6.66)
    var crossing = false
  }
  private var homeBasinApproach: HomeBasinApproach?
  private var homeRoutine: HomeRoutine?
  private var pendingEmergencyRelief = false
  private(set) var hygieneGarmentDynamics = BungalowGarmentDynamics()
  private(set) var homePoseOffset = SIMD3<Float>.zero
  var activeHomeAction: HomeAction? { homeRoutine?.action }
  var homeRoutineIsPerforming: Bool { homeRoutine?.phase == .enter || homeRoutine?.phase == .active }
  private(set) var bungalowActivities = BungalowActivities()
  var physicsCrate = QuarterPhysicsCrate()
  private(set) var physicsWorld: QuarterPhysicsWorld?
  /// Keep the last validated crate visible and solid if the experiment pauses.
  private(set) var physicsCrateVisible = false
  private(set) var physicsFailure: String?
  private let experimentalPhysics: Bool
  var input = QuarterInput()
  private(set) var wardrobeDisplay: WardrobeDisplay?
  var yaw: Float = .pi / 2
  var shoulderView = true
  var zoomScale: Float = 1
  mutating func zoom(_ delta: Float) {
    guard delta.isFinite else { return }
    zoomScale = max(0.46, min(1.45, zoomScale * exp(-delta * 0.08)))
  }
  var pitch: Float = 0.21
  var facing: Float = .pi / 2
  var crouch: Float = 0
  var gait: Float = 0
  var stride: Float = 0
  var gaitBlend: Float = 0
  private(set) var leftPlant: QuarterFootPlant?
  private(set) var rightPlant: QuarterFootPlant?
  private(set) var upperBody = QuarterUpperBody()
  var greetingEyes = GreetingEyes()
  var replyEyes = GreetingEyes()
  private(set) var replyingResident: Int?
  private var greetingLook: (eyes: V3, until: Float, household: String?)?
  private var gestureStarted: Float?
  private var idrisGestureDuration: Float = 0
  private(set) var kavyaGreetingWeight: Float = 0
  private(set) var idrisGreetingWeight: Float = 0
  private let phoneAvailable: Bool
  private var phoneProgress: Float = 0
  private(set) var phoneFraming: Float = 0
  var phonePoseWeight: Float { phoneProgress * phoneProgress * (3-2*phoneProgress) }
  var phoneIsHeld: Bool {
    phoneAvailable && input.phone && !scene.driving && transfer == nil && input.axes == .zero && input.turn == 0
      && chaiExchange == nil
      && !input.crouch && !input.squat && !input.serveTea && jumpHeight == 0
      && crouch < 0.05 && squat < 0.05 && simd_length_squared(lastWalkVelocity) < 0.04
      && gestureStarted == nil && kavyaGreetingWeight < 0.02 && idrisGreetingWeight < 0.02
  }
  var phoneWeatherCode: Int {
    if weather.rain >= 0.65 { return 3 }
    if weather.rain >= 0.15 { return 2 }
    if weather.cover >= 0.6 { return 1 }
    return 0
  }
  var phoneReadout: String {
    let conditions = ["Clear", "Cloudy", "Rain", "Heavy rain"]
    return cityClock.display + " · " + conditions[phoneWeatherCode]
  }
  private var suppressPendingGlance = false
  var daylightSeconds: Float = 0
  var kavyaClimate = CastClimate()
  var idrisClimate = CastClimate()
  private(set) var blindDown = false
  private(set) var blindPosition: Float = 0
  var dusk: Float {
    let phase = daylightSeconds.truncatingRemainder(dividingBy: 720)
    let t = max(0, min(1, (min(phase, 720 - phase) - 100) / 200))
    return t * t * (3 - 2 * t)
  }
  var weather = QuarterWeather()
  private(set) var regionalExposure = RegionalExposure()
  private(set) var avenue = AvenueLife()
  private(set) var teaStudy = TeaStudy()
  var time: Float = 0
  var transfer: DriverTransfer?
  var wheelAngle: Float = 0
  var pitchLoad: Float = 0
  var rollLoad: Float = 0
  var brakeLights = false
  private var directionDelay: Float = 0
  var steerAngle: Float = 0
  var restartCount = 0
  var event = ""
  private(set) var spokenLine = false
  var eventTime: Float = 0
  private var clock = FixedStepClock()
  static let shelf = Bounds([15.1, 2.1], [17.1, 3.3])
  static let shelfHeight: Float = 1.38
  private var lastWalkVelocity = SIMD2<Float>.zero
  var groundVelocity: SIMD2<Float> {
    scene.driving ? scene.car.forward * scene.speed : lastWalkVelocity
  }
  private var regionalGaitResponse = DampedResponse3()
  private(set) var regionalTurnWeight: Float = 0
  var regionalMovement: Bool { layout.footprint == RegionalAtlas.bounds }
  private static let walkSpeed: Float = 1.58
  private static let runSpeed: Float = 3.35
  private static let sprintSpeed: Float = 5.2
  private static let homeSprintSpeed: Float = 4.7
  var dev = TeaResident()
  var walkers = PavementWalker.initial
  var jumpHeight: Float = 0
  var verticalSpeed: Float = 0
  private var landingRecovery: Float = 0
  private static let jumpSpeed: Float = 3.75
  private var activeJumpSpeed: Float = 3.75
  private var highHomeJump = false
  // Keep the actor beneath the 2.35 m doorway heads throughout the home.
  private static let homeJumpClearance: Float = 0.60
  private static let landingDuration: Float = 0.22
  // The leg phase changes sign at contact. Hold open hands through the
  // compression, then release them with the same clock as the knees.
  var landingHandWeight: Float {
    simd_smoothstep(Float(0), 0.75, landingRecovery / Self.landingDuration)
  }
  var legPosePhase: Float {
    if jumpHeight > 0 {
      return min(1, max(0.001, (activeJumpSpeed - verticalSpeed) / (2 * activeJumpSpeed)))
    }
    guard landingRecovery > 0 else { return 0 }
    let progress = 1 - landingRecovery / Self.landingDuration
    return -max(0.001, min(progress / 0.25, (1 - progress) / 0.75))
  }
  var squat: Float = 0
  var regionalLife = RegionalLife()
  private(set) var footfalls = RegionalFootfalls()
  private var regionalMotionActors: [String: RegionalLocomotion] = [:]
  func actorMotion(_ id: String) -> RegionalLocomotion.Sample? { regionalMotionActors[id]?.sample }

  // Only fixed roster IDs enter this table. Animation clocks are evicted
  // on departure, but a brief range crossing must not dry a garment.
  private var garments: [String: (climate: CastClimate, time: Float)] = [:]
  func actorClimate(_ id: String) -> CastClimate {
    if id == "resident.0" { return idrisClimate }
    return garments[id]?.climate ?? CastClimate()
  }

  private mutating func updateRegionalMotion(_ dt: Float) {
    let audible = !scene.driving && transfer == nil
    footfalls.advance(dt, audible:audible)
    footfalls.shopStep(dev,working:devAtWork,
      audible:audible && simd_distance_squared(dev.position,scene.player.position) <= RegionalFootfalls.rangeSquared,
      dt:dt)
    var active = Set<String>()
    func ingest(_ id: String, _ position: SIMD2<Float>, _ heading: Float,
                _ distance: Float, _ cycle: Float, _ weight: Float, walking: Bool = true) {
      active.insert(id)
      var motion = regionalMotionActors[id] ?? RegionalLocomotion()
      if id != "resident.0", RegionalSkinnedCast.enabled {
        let point = id == "home.dev" && devAtWork ? dev.position : position
        let covered = PhotoCastPreview.sheltered(point,layout:layout)
        let prior = garments[id]
        var climate = prior?.climate ?? CastClimate()
        // Offscreen routes aren't simulated. Approximate a gap once at
        // reentry using current exposure, bounded to one engine interval.
        let gap = time - (prior?.time ?? time)
        let elapsed = gap > dt*1.5 ? min(Float(SceneAtmosphereExposure.maximumElapsedSeconds),gap) : dt
        let travel = gap > dt*1.5 || !walking ? .zero : motion.garmentVelocity(to:position,seconds:dt)
        climate.advance(weather:weather,covered:covered,dt:elapsed,velocity:travel)
        garments[id] = (climate,time)
      }
      let seed = Float(id.utf8.reduce(UInt32(0)) { ($0 &* 31) &+ UInt32($1) } % 101) / 101
      _ = motion.advance(root: Pose(position: position, heading: heading), seconds: dt,
                         cycleDistance: distance, seedCycle: cycle, idleOffset: seed, expectedWeight: weight)
      if walking, motion.stepped {
        let near = simd_distance_squared(position,scene.player.position) <= RegionalFootfalls.rangeSquared
        let wet = PhotoCastPreview.sheltered(position,layout:layout) ? 0 : weather.wetness
        footfalls.record(&motion, actor:id, at:position, wetness:wet, seed:UInt32(seed*10000), audible:audible && near)
      }
      regionalMotionActors[id] = motion
    }
    for actor in householdLife.local {
      let p = actor.pose
      let identity = actor.routine.person.usesTeaPerformance ? "dev" :
        RegionalResident.roster[actor.routine.person.appearance.rawValue].name.lowercased()
      let length = RegionalSkinnedCast.cycleDistance(identity) ?? actor.routine.walkCycleDistance
      ingest("home." + actor.routine.person.id, p.point, p.heading, length, p.cycle, p.speed,
             walking: !(actor.routine.person.usesTeaPerformance && devAtWork))
    }
    for actor in regionalLife.market.walkers {
      let p = actor.pose
      let resident = RegionalResident.roster[actor.index]
      let gait = RegionalLocomotion.gait(for:simd_length(p.velocity))
      let length = RegionalSkinnedCast.cycleDistance(resident.name.lowercased(),gait:gait) ?? resident.walkCycleDistance
      ingest("market.\(actor.index)", p.position, p.heading, length, p.cycle, p.pace)
    }
    for actor in regionalLife.local {
      let p = actor.pose
      let resident = RegionalResident.roster[actor.index]
      let fallback: Float = actor.index == 0 && photoCastEnabled ? 1.22 * 0.86 : resident.walkCycleDistance
      let gait = RegionalLocomotion.gait(for:simd_length(p.velocity))
      let distance = RegionalSkinnedCast.cycleDistance(resident.name.lowercased(),gait:gait) ?? fallback
      let seedCycle = p.cycle * RegionalResident.roster[actor.index].walkCycleDistance / distance
      ingest("resident.\(actor.index)", p.position, p.heading, distance, seedCycle, p.pace, walking: !actor.surveyOverride)
    }
    for walker in walkers {
      let length = RegionalSkinnedCast.cycleDistance(walker.name) ?? walker.adult.walkingStrideLength
      ingest("street." + walker.name, walker.position, walker.heading, length, walker.cycle, walker.pace)
    }
    regionalMotionActors = regionalMotionActors.filter { active.contains($0.key) }
  }
  var householdLife = HouseholdLife()
  private(set) var devDepartureHeld = false
  private(set) var devClockDelay: Float = 0
  private var householdGreetingAfter: [String: Float] = [:]
  /// Small fixture layouts retain their original always-present shopkeeper.
  var devAtWork: Bool { !KavyaBungalow.isLayout(layout) && (layout.footprint != RegionalAtlas.bounds || householdLife.devAtWork) }
  var encounters = Array(repeating: NeighborEncounter(), count: QuarterAdult.allCases.count)
  var cityClock: QuarterCityClock { QuarterCityClock(seconds: daylightSeconds) }
  private func seesPlayer(
    at p: SIMD2<Float>, heading: Float, range: Float = 4, checkHeading: Bool = true
  ) -> Bool {
    let delta = scene.player.position - p
    let d = simd_length(delta)
    guard !scene.driving && transfer == nil && d < range && d > 0.001,
      !checkHeading || simd_dot(delta, SIMD2(sin(heading), -cos(heading))) >= -0.37 * d
    else { return false }
    func clear(_ blockers: [Bounds]) -> Bool {
      FollowCamera.clearDistance(
        from: p, toward: scene.player.position, blockers: blockers,
        padding: 0.035) >= d - 0.01
    }
    guard clear(layout.pedestrianObstacles), clear(QuarterLandmarks.parking) else { return false }
    // Perform the short sight ray in vehicle space so the hatch occludes at every heading.
    let car = scene.car
    let side = SIMD2(-car.forward.y, car.forward.x)
    func local(_ point: SIMD2<Float>) -> SIMD2<Float> {
      let r = point - car.position
      return [simd_dot(r, side), simd_dot(r, car.forward)]
    }
    return FollowCamera.clearDistance(
      from: local(p), toward: local(scene.player.position),
      blockers: [Bounds([-0.88, -2.14], [0.88, 2.14])], padding: 0.02) >= d - 0.01
  }
  var canGreetDev: Bool {
    devAtWork && !devDepartureHeld && available(.dev) && dev.canGreet(scene.player.position)
      && seesPlayer(at: dev.position, heading: dev.heading)
  }
  private func available(_ who: QuarterAdult) -> Bool {
    let e = encounters[who.rawValue]
    return transfer == nil && !scene.driving && jumpHeight == 0 && !e.needsSpace && e.cooldown == 0
      && simd_length_squared(lastWalkVelocity) < 7
  }
  private mutating func advanceNeighbors(_ dt: Float) {
    let player = scene.player.position
    let minute = cityClock.minute
    let previousMinute = QuarterCityClock(seconds: max(0, daylightSeconds - dt)).minute
    if devAtWork && devDepartureHeld {
      // Preserve the existing collision-aware return path until Dev reaches his desk.
      dev.makeRoom()
      dev.advance(dt, player: player, onFoot: false, bodyPresent: !scene.driving, smoothLocomotion: regionalMovement)
    } else if devAtWork {
      let visible = seesPlayer(at: dev.position, heading: dev.heading)
      let scheduled = minute != previousMinute && [720, 960, 1140].contains(minute)
      observe(.dev, at: dev.position, heading: dev.heading, visible: visible, dt: dt)
      dev.advance(
        dt, player: player, onFoot: visible && !encounters[QuarterAdult.dev.rawValue].needsSpace,
        checkDoor: scheduled, bodyPresent: !scene.driving, smoothLocomotion: regionalMovement)
    }
    for i in walkers.indices {
      let w = walkers[i]
      let footfalls =
        simd_length_squared(lastWalkVelocity) > 0.35 && w.pace > 0.3
        && seesPlayer(at: w.position, heading: w.heading, range: 1.35, checkHeading: false)
      let glancing = encounters[w.adult.rawValue].listenBehind(dt, footsteps: footfalls)
      let seen = seesPlayer(at: w.position, heading: w.heading)
      observe(w.adult, at: w.position, heading: w.heading, visible: seen, dt: dt)
      let response = encounters[w.adult.rawValue]
      // The two east-side lanes neighbor each other; Ritu is on the opposite pavement.
      let other = i < 2 ? walkers[1 - i].position : walkers[0].position
      walkers[i].advance(
        dt, player: scene.driving ? nil : player, car: scene.car, other: other,
        playerVelocity: lastWalkVelocity, cityMinute: minute,
        conversation: (response.pause > 0 && seen && simd_distance(player, w.position) < 2.5)
          || (glancing
            && seesPlayer(at: w.position, heading: w.heading, range: 1.6, checkHeading: false)),
        giveSpace: response.needsSpace,
        shopEntrance: regionalMovement ? layout.interiors[DistrictLayout.bootstrapRoomIndex]?.doorway : nil)
    }
  }
  private mutating func observe(
    _ adult: QuarterAdult, at p: SIMD2<Float>, heading: Float,
    visible: Bool, dt: Float
  ) {
    let f = Pose(position: .zero, heading: yaw).forward
    let wish = f * input.axes.y + SIMD2(-f.y, f.x) * input.axes.x
    let offset = scene.player.position - p
    let pressing = simd_dot(wish, -offset) > 0.45 * simd_length(offset)
    let hadSpaceRequest = encounters[adult.rawValue].needsSpace
    if encounters[adult.rawValue].observe(
      dt, adult: adult, visible: visible, offset: offset,
      velocity: lastWalkVelocity, walkingToward: pressing, heading: heading)
    {
      message(adult.spaceLine, spoken: true)
    }
    if adult == .dev && !hadSpaceRequest && encounters[adult.rawValue].needsSpace { dev.makeRoom() }
  }
  private mutating func greet(_ adult: QuarterAdult) {
    var hold: Float = 2.8
    let reply: String
    switch adult {
    case .dev:
      dev.greet()
      reply = "Dev: Fresh chai at the copper urn. Help yourself."
    case .mei:
      let busy = walkers[0].wait <= 0
      hold = busy ? 0.45 : 2.3
      reply = busy ? "Mei: Sorry, delivery first!" : "Mei: Made the delivery. Good to see you."
    case .amara:
      reply =
        cityClock.minute < 720
        ? "Amara: Morning walks end here for me. Have you tried the chai?"
        : "Amara: I take my break here. Have you tried the chai?"
    case .ritu:
      hold = 1.8
      reply =
        walkers[2].wait > 0
        ? "Ritu: I’m waiting for the ticket counter." : "Ritu: I’m just checking the queue."
    case .kavya: return
    }
    // The speaker pauses for the reply. Take one eye point from that accepted
    // greeting, and release it before the speaker resumes their route.
    if let at = adult == .dev ? dev.position : walkers.first(where: { $0.adult == adult })?.position {
      lookAtSpeaker(at, eyeHeight: adult.eyeHeight, duration: hold)
    }
    encounters[adult.rawValue].pause = hold
    encounters[adult.rawValue].cooldown = hold + 5
    message(reply, spoken: true)
  }
  private mutating func lookAtSpeaker(_ position: SIMD2<Float>, eyeHeight: Float, duration: Float, resident: Int? = nil,
                                      household: String? = nil) {
    guard !suppressPendingGlance else { return }
    let eyes = V3(position.x, Self.floor(at: position) + eyeHeight, position.y)
    if resident != replyingResident { replyEyes = GreetingEyes() }
    replyingResident = resident
    greetingLook = (eyes, time + min(1.15, duration), household)
  }

  private mutating func startGreetingGesture(idrisDuration: Float = 0) {
    guard !scene.driving, transfer == nil, input.axes == .zero, input.turn == 0,
      !input.crouch, !input.squat, jumpHeight == 0, crouch < 0.05, squat < 0.05,
      simd_length_squared(lastWalkVelocity) < 0.04 else { return }
    gestureStarted = time
    idrisGestureDuration = max(0, min(1.8, idrisDuration))
  }

  private mutating func advanceGreetingGesture(_ dt: Float, jumped: Bool) {
    if scene.driving || transfer != nil {
      gestureStarted = nil
      kavyaGreetingWeight = 0
      idrisGreetingWeight = 0
      return
    }
    if input.axes != .zero || input.turn != 0 || input.crouch || input.squat || jumped
        || jumpHeight > 0 || crouch > 0.05 || squat > 0.05
        || simd_length_squared(lastWalkVelocity) >= 0.04 {
      gestureStarted = nil
    }
    func envelope(_ age: Float, _ duration: Float) -> Float {
      guard age >= 0, age < duration, duration > 0 else { return 0 }
      func smooth(_ x: Float) -> Float {
        let t = min(1, max(0, x))
        return t*t*(3-2*t)
      }
      return smooth(age/0.28) * smooth((duration-age)/0.42)
    }
    let age = gestureStarted.map { time-$0 } ?? .infinity
    let kavyaTarget = envelope(age, 1.8)
    let idrisTarget = envelope(age-0.14, idrisGestureDuration)
    let blend = min(1,dt*10)
    kavyaGreetingWeight += (kavyaTarget-kavyaGreetingWeight)*blend
    idrisGreetingWeight += (idrisTarget-idrisGreetingWeight)*blend
    if age >= 2.1 { gestureStarted = nil }
  }

  private mutating func advancePhone(_ dt: Float, jumped: Bool) {
    guard phoneAvailable else { return }
    if scene.driving || transfer != nil {
      input.cancelPhone()
      phoneProgress = 0
      phoneFraming = 0
      return
    }
    let interrupted = input.axes != .zero || input.turn != 0 || input.crouch || input.squat
      || input.serveTea || jumped || jumpHeight > 0
    if interrupted { input.cancelPhone() }
    // An accepted greeting completes before the handset starts moving.
    // Clear the glance only once that response has finished.
    if phoneIsHeld { greetingLook = nil }
    let rate: Float = phoneIsHeld ? 1/0.45 : (interrupted ? 1/0.12 : 1/0.35)
    phoneProgress = min(1,max(0,phoneProgress + dt * rate * (phoneIsHeld ? 1 : -1)))
    phoneFraming += (phonePoseWeight-phoneFraming) * min(1,dt*6)
    if phonePoseWeight == 0 && phoneFraming < 0.001 { phoneFraming = 0 }
  }

  private mutating func speakerAngles() -> SIMD2<Float>? {
    guard var glance = greetingLook else { return nil }
    var reach: Float = 2
    if let id = glance.household {
      guard let actor = householdLife.local.first(where: { $0.routine.person.id == id }) else {
        greetingLook = nil
        return nil
      }
      let position = actor.pose.point
      // An accepted counter conversation can span the entire counter.
      if actor.pose.activity == .atWork { reach = Self.sellerReach }
      let height = RegionalResident.roster[actor.routine.person.appearance.rawValue].eyeHeight
      glance.eyes = V3(position.x, Self.floor(at:position) + height, position.y)
      greetingLook = glance
    }
    let p = scene.player.position
    let offset = SIMD2(glance.eyes.x, glance.eyes.z) - p
    let distance = simd_length(offset)
    let forward = Pose(position: .zero, heading: facing).forward
    guard time < glance.until, input.axes == .zero, input.turn == 0,
          !input.serveTea, jumpHeight == 0, (0.25...reach).contains(distance),
          simd_dot(offset, forward) > -0.15 * distance else {
      greetingLook = nil
      return nil
    }
    let bearing = atan2(offset.x, -offset.y)
    let turn = atan2(sin(facing - bearing), cos(facing - bearing))
    // The idle, crouch and squat clips place the pupils at 1.534, 1.205
    // and 1.080 m respectively. Squat blends over the crouched pose.
    let crouchedEye = QuarterAdult.kavya.eyeHeight - 0.329 * crouch
    let eye = Self.floor(at: p) + crouchedEye + squat * (1.080 - crouchedEye)
    // The rib cage contributes another 23% of the cervical yaw at rest.
    return [turn / 1.23, atan2(eye - glance.eyes.y, distance)]
  }

  // The service handle faces the shop aisle. Interactions require a reachable,
  // stationary standing pose on that side of the counter.
  static let tap = SIMD2<Float>(19.61, 4.25)
  static let servingStance = SIMD2<Float>(19.30, 4.046)
  private(set) var harbourRun = HarbourRun()
  private(set) var chaiExchange: ChaiExchange?
  var offersDelivery: Bool {
    regionalMovement && !isDenseCoast && harbourRun.stage == .available && teaFill == 1 && canServeTea
  }
  var reachableLine: HarbourRun.Line? {
    guard let reach = lineApproach, reach.facing else { return nil }
    return reach.line
  }

  var lineApproach: (line: HarbourRun.Line, facing: Bool)? {
    guard harbourRun.working, !scene.driving, transfer == nil, jumpHeight == 0, landingRecovery == 0,
          input.axes == .zero, input.turn == 0, simd_length_squared(lastWalkVelocity) < 0.0025,
          !input.phone, phonePoseWeight < 0.05, !input.crouch, !input.squat, crouch < 0.05, squat < 0.05 else { return nil }
    let p = scene.player.position
    let forward = Pose(position: .zero, heading: yaw).forward
    for line in HarbourRun.Line.allCases where harbourRun.attached(line) {
      let delta = line.bollard - p
      let distance = simd_length(delta)
      guard distance > 0, distance <= 1.55, p.y < RegionalAtlas.berthLip.lower.y else { continue }
      // The last part of the reach is over the raised quay cap. A vehicle
      // parked across the approach must not let a hand reach through it.
      let car = scene.car
      let side = SIMD2(-car.forward.y, car.forward.x)
      for i in 0...5 {
        let offset = p + delta * (Float(i) / 5) - car.position
        if abs(simd_dot(offset, side)) < 0.94 && abs(simd_dot(offset, car.forward)) < 2.22 { return nil }
      }
      return (line,simd_dot(delta,forward) >= 0.74 * distance)
    }
    return nil
  }

  private mutating func advanceChaiExchange(_ dt: Float, jumped: Bool) {
    guard var trade = chaiExchange else { return }
    let age = time-trade.started
    if trade.interrupted == nil {
      if jumped || input.axes != .zero || scene.driving || transfer != nil
          || simd_distance(scene.player.position,trade.player)>0.26
          || jumpHeight>0.04 || input.crouch || input.squat
          || !regionalLife.local.contains(where:{ $0.index == 0 }) {
        trade.interrupt(at:age)
        chaiExchange = trade
        if harbourRun.stage == .delivering { message("You kept the flask · Meet Idris to try again") }
      } else if age>=ChaiExchange.transfer && harbourRun.stage == .delivering {
        harbourRun.handOver()
        _ = regionalLife.greet(0,time:time)
        startGreetingGesture(idrisDuration:1.42)
        message("Idris: Still hot! Can you cast off both lines? We’ll miss the tide.",spoken:true)
      }
    }
    if age >= trade.finishedAt {
      if harbourRun.stage == .delivering { regionalLife.allowChaiRetry(at:time) }
      chaiExchange = nil
    } else {
      regionalLife.stepToChai(trade,time:time,dt:dt)
    }
  }

  private mutating func advanceHarbour(_ dt: Float, jumped: Bool) {
    guard harbourRun.stage != .available && harbourRun.stage != .delivering else { return }
    let line = !jumped && input.serveTea ? reachableLine : nil
    if let end = harbourRun.tick(dt, holding: line) {
      message(harbourRun.working ? "The \(end.name) line is free" : "Both lines clear. Watch the launch leave.")
    }
  }

  var teaFill: Float = 0
  var teaReach: Float = 0
  var dispensing = false
  private var aligningToTap = false
  var canServeTea: Bool {
    let p = scene.player.position
    let handSide = Self.tap.y - 0.18
    return harbourRun.stage != .delivering && !scene.driving && jumpHeight == 0
      && squat < 0.05 && !input.squat && transfer == nil
      && crouch < 0.05 && !input.crouch
      && input.axes == .zero && (aligningToTap || simd_length_squared(lastWalkVelocity) < 0.0025)
      && p.x >= Self.tap.x - 0.90 && p.x <= Self.tap.x - 0.19
      && abs(p.y - handSide) < 0.55
  }
  var observingTea: Bool { canServeTea && input.counterView && stride < 0.1 }
  private mutating func updateTea(_ dt: Float) {
    let serving = canServeTea && input.serveTea && teaFill < 1
    if serving {
      let desired = Float.pi / 2
      let delta = atan2(sin(desired - facing), cos(desired - facing))
      facing += max(-dt * 6, min(dt * 6, delta))
      scene.player.heading = facing
    }
    let ready =
      serving && simd_distance(scene.player.position, Self.servingStance) < 0.012
      && abs(sin(facing - Float.pi / 2)) < 0.15 && cos(facing - Float.pi / 2) > 0
    teaReach += max(-dt * 4, min(dt * 3.4, (ready ? 1 : 0) - teaReach))
    dispensing = ready && teaReach > 0.85
    if dispensing {
      teaFill = min(1, teaFill + dt * 0.67)
      if teaFill == 1 {
        dispensing = false
        message("Cutting chai is ready")
      }
    }
  }

  static let serviceCounter = Bounds([19.65, 2.55], [20.37, 8.5])
  static let benchLegs: [Bounds] = [Float(15.16), 17.04].flatMap { x in
    [Float(2.16), 3.24].map { z in Bounds([x - 0.033, z - 0.033], [x + 0.033, z + 0.033]) }
  }
  static let lowSpeedSteeringLock: Float = 0.57
  static let axle: Float = 2.52
  static let tire: Float = 0.318
  init(_ layout: StreetLayout, phoneAvailable: Bool? = nil,
       experimentalPhysics: Bool = ProcessInfo.processInfo.environment["MONSOON_EXPERIMENTAL_PHYSICS"].map { $0 == "1" }
         ?? (Bundle.main.object(forInfoDictionaryKey: "MonsoonExperimentalPhysics") as? Bool == true),
       hygiene: BungalowHygiene = BungalowHygiene()) {
    self.layout = layout
    isDenseCoast = layout.footprint == RegionalAtlas.bounds && DenseCoast.enabled
    avenue = AvenueLife(regional:layout.footprint == RegionalAtlas.bounds && !isDenseCoast
      && ProcessInfo.processInfo.environment["MR_AVENUE_TRAFFIC"] != "0")
    self.hygiene = hygiene
    let usePhotoCast = PhotoCastPreview.isEnabled(in: layout)
    photoCastEnabled = usePhotoCast
    self.phoneAvailable = phoneAvailable ?? usePhotoCast
    self.experimentalPhysics = experimentalPhysics && !KavyaBungalow.isLayout(layout)
    scene = StreetSimulation(layout: layout).snapshot
    if isDenseCoast {
      // loadRegion supplies both start positions, including on an R restart.
      yaw = 0
      facing = 0
      scene.car.heading = .pi / 2
    } else if KavyaBungalow.isLayout(layout) {
      wardrobeDisplay = WardrobeDisplay()
      yaw = .pi
      facing = .pi
      walkers = []
    }
    scene.player.heading = facing
    if self.experimentalPhysics {
      do {
        physicsWorld = try QuarterPhysicsWorld(layout: layout, player: scene.player.position)
        physicsCrateVisible = true
      } catch {
        physicsFailure = "Experimental physics could not start: \(error)"
        event = physicsFailure!
        eventTime = 1.6
      }
    }
  }
  /// Render-only frames must not retain a full, independently cloned physics world.
  /// They are immutable playback snapshots and must not be advanced as simulations.
  func presentationSnapshot() -> QuarterSession {
    var snapshot = self
    snapshot.physicsWorld = nil
    return snapshot
  }

  static func frozenCrateAllowsWalk(from start: SIMD2<Float>, to next: SIMD2<Float>,
                                    crate: QuarterPhysicsCrate, radius: Float) -> Bool {
    let rotation = simd_float3x3(crate.orientation)
    let extent = QuarterPhysicsCrate.halfExtent
    let half = SIMD2(
      abs(rotation.columns.0.x) * extent.x + abs(rotation.columns.1.x) * extent.y + abs(rotation.columns.2.x) * extent.z,
      abs(rotation.columns.0.z) * extent.x + abs(rotation.columns.1.z) * extent.y + abs(rotation.columns.2.z) * extent.z)
      + SIMD2(repeating: radius)
    let center = SIMD2(crate.position.x, crate.position.z)
    func penetration(_ p: SIMD2<Float>) -> Float {
      let remaining = half - abs(p - center)
      return min(remaining.x, remaining.y)
    }
    let before = penetration(start), after = penetration(next)
    if after < 0 { return true }
    // If the solver stopped with an overlap, permit only stationary movement or
    // movement that reduces penetration. This avoids trapping a player inside.
    return before >= 0 && (next == start || after < before - 0.000001)
  }

  /// Sweep a conservative crate footprint against the game's oriented car box.
  /// Jolt's local test world does not yet contain a moving vehicle body.
  static func crateSweepTouchesCar(from old: QuarterPhysicsCrate, to next: QuarterPhysicsCrate,
                                   car: Pose) -> Bool {
    // A sphere around the entire box contains every possible orientation,
    // including any rotation between the two reported physics transforms.
    let radius = simd_length(QuarterPhysicsCrate.halfExtent)
    let forward = car.forward, side = SIMD2(-forward.y, forward.x)
    let start = SIMD2(old.position.x, old.position.z) - car.position
    let end = SIMD2(next.position.x, next.position.z) - car.position
    let origin = SIMD2(simd_dot(start, forward), simd_dot(start, side))
    let direction = SIMD2(simd_dot(end - start, forward), simd_dot(end - start, side))
    let limits = SIMD2(2.18 + radius, 0.90 + radius)
    var lo: Float = 0, hi: Float = 1
    for axis in 0..<2 {
      if abs(direction[axis]) < 0.000001 {
        if abs(origin[axis]) > limits[axis] { return false }
      } else {
        let a = (-limits[axis] - origin[axis]) / direction[axis]
        let b = (limits[axis] - origin[axis]) / direction[axis]
        lo = max(lo, min(a, b)); hi = min(hi, max(a, b))
        if lo > hi { return false }
      }
    }
    return true
  }

  mutating func look(dx: Float, dy: Float) {
    guard dx.isFinite, dy.isFinite else { return }
    if dx != 0 { input.gazeFollowsTravel = false }
    if dx != 0 || dy != 0 {
      greetingLook = nil
      // A mouse event can arrive after E but before the simulation consumes it.
      if input.interact { suppressPendingGlance = true }
    }
    yaw = (yaw + dx * 0.0028).remainder(dividingBy: 2 * .pi)
    pitch = min(1.07, max(-0.32, pitch + dy * 0.0025))
  }

  /// A window may resume before the next fixed tick. Until then its last
  /// simulation state cannot supply live engine, rain or contact audio.
  private(set) var awaitingAudioTick = false

  var usesSurfaceAudio: Bool {
    regionalMovement || (TeaStudy.enabled && !KavyaBungalow.isLayout(layout))
  }

  mutating func advance(_ elapsed: Double) {
    let steps = clock.advance(elapsedSeconds: elapsed).fixedSteps
    if steps > 0 { awaitingAudioTick = false }
    for _ in 0..<steps {
      let dt = Float(StreetSimulation.fixedStep)
      let before = restartCount
      let airborne = jumpHeight > 0
      tick(dt)
      if regionalMovement && (scene.driving || transfer != nil || phonePoseWeight > 0 || teaReach > 0) {
        greetingEyes = GreetingEyes()
        replyEyes = GreetingEyes()
        replyingResident = nil
      }
      if avenue.active && before == restartCount {
        let inside = layout.interiors[DistrictLayout.bootstrapRoomIndex]?.bounds.contains(scene.controlledPose.position) == true
        var people = walkers.prefix(32).map(\.position)
        if avenue.isRegional {
          people.append(contentsOf:householdLife.local.prefix(32).map { $0.pose.point })
          people.append(contentsOf:regionalLife.local.prefix(16).map { $0.pose.position })
        }
        let sweep = avenue.isRegional ?
          transfer.map { CityCircuit.doorSweep(car:scene.car,outside:$0.outside) } : nil
        avenue.step(dt,scene:scene,walkers:people,
                    rain:weather.rain,dusk:dusk,inside:inside,sweep:sweep)
      }
      if usesSurfaceAudio {
        let walking = !scene.driving && transfer == nil && jumpHeight == 0 && before == restartCount
        if !walking && teaStudy.latest != nil { teaStudy.silenceContact() }
        teaStudy.advance(dt, weather: weather, left: walking ? leftPlant : nil, right: walking ? rightPlant : nil,
                         player: scene.player.position, resident: dev, dispensing: dispensing,
                         present: devAtWork && !scene.driving,
                         landed: walking && airborne && landingRecovery > 0, heading: scene.player.heading,
                         region: regionalMovement ? layout : nil)
      }
    }
  }
  mutating func focusLost() {
    awaitingAudioTick = true
    harbourRun.interrupt()
    if let trade = chaiExchange { chaiExchange?.interrupt(at:time-trade.started) }
    teaStudy.silenceContact()
    footfalls.advance(0, audible:false)
    input.loseFocus()
    finishTeaHandoffPresentation()
    homeBasinApproach = nil
    if homeRoutine?.phase == .approach { homeRoutine = nil }
    if homeRoutine == nil { homePerformance.interrupt() }
    suppressPendingGlance = false
    upperBody = QuarterUpperBody()
    greetingEyes = GreetingEyes()
    replyEyes = GreetingEyes()
    replyingResident = nil
    greetingLook = nil
    gestureStarted = nil
    kavyaGreetingWeight = 0
    idrisGreetingWeight = 0
    phoneProgress = 0
    phoneFraming = 0
    leftPlant = nil
    rightPlant = nil
    lastWalkVelocity = .zero
    regionalGaitResponse = DampedResponse3()
    if regionalMovement { stride = 0; gaitBlend = 0; regionalTurnWeight = 0 }
    aligningToTap = false
    dispensing = false
    teaReach = 0
    clock = FixedStepClock()
  }
  static func floor(at p: SIMD2<Float>, layout: StreetLayout) -> Float {
    if KavyaBungalow.isLayout(layout), let floor = KavyaBungalow.interiorFloor(at:p) { return floor }
    return floor(at:p)
  }
  static func floor(at p: SIMD2<Float>) -> Float {
    if !CityPlan.bounds.contains(p) { return RegionalAtlas.CoastMarket.floor(at:p) ?? RegionalHomes.floor(at: p) ?? RegionalShops.floor(at: p) ?? RegionalAtlas.surface(p) }
    // Pedestrian pavements have short sloped kerbs at both edges.
    let distance = abs(abs(p.x) - 8.5)
    let crossDistance = CityPlan.avenueCrossings.map { abs(p.y - $0) }.min()!
    let ramp = min(1, max(0, (crossDistance - 3.2) / 0.8))
    return 0.038 + 0.307 * min(1, max(0, (0.96 - distance) / 0.22)) * ramp
  }
  private func clearWalk(_ p: SIMD2<Float>, height: Float, car: Bool = true,
                         clearance: Float = 0) -> Bool {
    let radius: Float = 0.28 + clearance
    if KavyaBungalow.isLayout(layout), !bungalowNeighbors.people.allSatisfy({ neighbor in
      simd_distance(p,neighbor.position) >= min(0.65,simd_distance(scene.player.position,neighbor.position))
    }) { return false }
    if physicsCrateVisible && physicsWorld == nil &&
      !Self.frozenCrateAllowsWalk(from: scene.player.position, to: p, crate: physicsCrate, radius: radius) {
      return false
    }
    guard (!KavyaBungalow.isLayout(layout) || !bungalowDoors.blockers.contains(where: { $0.contains(p, margin: radius) })),
      (layout.footprint != RegionalAtlas.bounds || RegionalAtlas.passable(p, radius: radius)),
      (layout.footprint != RegionalAtlas.bounds || !KesarOutcrop.blocksWalk(from: scene.player.position, to: p, radius: radius)),
      playableBounds.contains(p, margin: -radius),
      !layout.pedestrianObstacles.contains(where: { $0.contains(p, margin: radius) }),
      InhabitedRooms.at(p)?.furniture.contains(where: { $0.contains(p, margin: radius) }) != true,
      (!devAtWork || simd_distance_squared(p, dev.position) >= (0.59 + clearance) * (0.59 + clearance)),
      !householdLife.local.contains(where: { actor in
        if actor.routine.person.usesTeaPerformance && devAtWork { return false }
        let next = simd_distance_squared(p, actor.pose.point)
        let before = simd_distance_squared(scene.player.position, actor.pose.point)
        return next < (0.62 + clearance) * (0.62 + clearance)
          && !(before < 0.62 * 0.62 && next > before)
      }),
      !walkers.contains(where: { simd_distance($0.position, p) < 0.64 + clearance }),
      !TeaResident.stool.contains(p, margin: radius),
      !QuarterLandmarks.furniture.contains(where: { $0.contains(p, margin: radius) }),
      !QuarterLandmarks.parking.contains(where: { $0.contains(p, margin: radius) }),
      !regionalLife.local.contains(where: { simd_distance(p,$0.pose.position)<0.62 + clearance }),
      !Self.serviceCounter.contains(p, margin: radius),
      !Self.benchLegs.contains(where: { $0.contains(p, margin: radius) }),
      !(height > Self.shelfHeight && Self.shelf.contains(p, margin: radius))
    else { return false }
    if regionalLife.market.blocked(p, half:SIMD2(repeating:radius)) { return false }
    if avenue.active && avenue.blocked(p,half:SIMD2(repeating:radius)) { return false }
    if LivingStudy.enabled && DistrictPlanting.blocked(p,half:SIMD2(repeating:radius)) { return false }
    if car {
      let d = p - scene.car.position
      let f = scene.car.forward
      return abs(simd_dot(d, f)) > 2.17 + radius || abs(simd_dot(d, [-f.y, f.x])) > 0.86 + radius
    }
    return true
  }
  private func clearCar(_ pose: Pose) -> Bool {
    let f = pose.forward
    let side = SIMD2(-f.y, f.x)
    let half = abs(f) * 2.18 + abs(side) * 0.90
    if regionalLife.market.blocked(pose.position, half:half) { return false }
    if avenue.active && avenue.blocked(pose.position,half:half) { return false }
    if LivingStudy.enabled && DistrictPlanting.blocked(pose.position,half:half) { return false }
    if layout.footprint == RegionalAtlas.bounds
      && KesarOutcrop.blocksCar(center: pose.position, forward: f, halfWidth: 0.90, halfLength: 2.18) {
      return false
    }
    if layout.footprint == RegionalAtlas.bounds && !CityPlan.bounds.contains(pose.position,margin:-3) {
      // The open shop thresholds are pedestrian-only.
      for x in RegionalAtlas.CoastMarket.openShops
        where abs(pose.position.x-x) <= 1.45+half.x && abs(pose.position.y-RegionalAtlas.CoastMarket.front) <= half.y {
        return false
      }
      if EasternGroves.blocksCar(pose) { return false }
      if RegionalAtlas.rebuilt && RegionalLandmarkPlan.blocked(pose.position,radius:2.36) { return false }
      for x: Float in [-0.90,0.90] { for z: Float in [-2.18,2.18] {
        if !RegionalAtlas.passable(pose.position + side*x + f*z,radius:0.05) { return false }
      }}
    }
    guard playableBounds.contains(pose.position - half),
      playableBounds.contains(pose.position + half)
    else { return false }
    for bounds in layout.buildings + QuarterLandmarks.parking {
      let h = (bounds.upper - bounds.lower) * 0.5
      let delta = pose.position - (bounds.lower + h)
      if abs(delta.x) <= h.x + half.x && abs(delta.y) <= h.y + half.y
        && abs(simd_dot(delta, f)) <= 2.18 + simd_dot(abs(f), h)
        && abs(simd_dot(delta, side)) <= 0.90 + simd_dot(abs(side), h)
      {
        return false
      }
    }
    if physicsCrateVisible {
      // Conservative stationary collision until a rotating vehicle controller
      // can return physically resolved contacts.
      let rotation = simd_float3x3(physicsCrate.orientation)
      let extent = QuarterPhysicsCrate.halfExtent
      let h = SIMD2(
        abs(rotation.columns.0.x) * extent.x + abs(rotation.columns.1.x) * extent.y + abs(rotation.columns.2.x) * extent.z,
        abs(rotation.columns.0.z) * extent.x + abs(rotation.columns.1.z) * extent.y + abs(rotation.columns.2.z) * extent.z)
      let d = pose.position - SIMD2(physicsCrate.position.x, physicsCrate.position.z)
      if abs(d.x) <= h.x + half.x && abs(d.y) <= h.y + half.y
        && abs(simd_dot(d, f)) <= 2.18 + simd_dot(abs(f), h)
        && abs(simd_dot(d, side)) <= 0.90 + simd_dot(abs(side), h) {
        return false
      }
    }
    let householdPositions = householdLife.local.compactMap { actor in
      actor.routine.person.usesTeaPerformance && devAtWork ? nil : actor.pose.point
    }
    for resident in (devAtWork ? [dev.position] : []) + walkers.map(\.position)
      + regionalLife.local.map({ $0.pose.position }) + householdPositions {
      let d = resident - pose.position
      if abs(simd_dot(d, f)) < 2.43 && abs(simd_dot(d, side)) < 1.15 { return false }
    }
    return true
  }
  mutating func reportBungalowEvening(_ text: String) {
    message(text, spoken: true)
    eventTime = 10
  }

  mutating func useBungalowHarvestedMint() { visitTea.collectMint() }

  private mutating func message(_ text: String, spoken: Bool = false) {
    event = text
    spokenLine = spoken
    eventTime = spoken ? 3.4 : 1.6
  }
  enum VisitTeaCommand {
    case mint, offer(Int), fill, brew, collect, serve(Int), drink, cleanup, cancel
    var label: String {
      switch self {
      case .mint: "Pick garden mint"
      case .offer: "Offer tea"
      case .fill: "Fill the kettle"
      case .brew: "Brew tea"
      case .collect: "Collect brewed tea"
      case .serve: "Serve tea"
      case .drink: "Drink tea"
      case .cleanup: "Clean up tea"
      case .cancel: "Put tea away"
      }
    }
  }

  var visitTeaCommand: VisitTeaCommand? {
    guard KavyaBungalow.isLayout(layout), stationaryPose.isNeutral, !bungalowPickup.held, !bungalowPickup.changing, physicsFailure == nil, !scene.driving, transfer == nil,
          homeRoutine == nil, homeBasinApproach == nil, visitShot == nil, jumpHeight == 0,
          crouch < 0.05, squat < 0.05, !input.crouch, !input.squat,
          input.axes == .zero, input.turn == 0, !input.jump, !input.stretch,
          simd_length_squared(lastWalkVelocity) < 0.04 else { return nil }
    let player = scene.player.position
    let forward = SIMD2<Float>(sin(yaw),-cos(yaw))
    let blockers = layout.pedestrianObstacles + bungalowDoors.blockers
    let guest = bungalowNeighbors.candidate(player:player,yaw:yaw,blockers:blockers)
    let fixture = BungalowActivities.candidate(player:player,yaw:yaw,doors:bungalowDoors)
    if visitTea.stage == .idle, bungalowNeighbors.kitchenRoute == nil, bungalowNeighbors.groupHostID == nil,
       bungalowCouple.game == nil, let guest, bungalowNeighbors.people[guest].visit == .visiting { return .offer(guest) }
    if (visitTea.stage == .idle || visitTea.stage == .offered) && !visitTea.mintCollected {
      let delta = BungalowVisitTea.mintPosition-player
      let distance = simd_length(delta)
      if distance > 0.05 && distance <= 1.3 && simd_dot(delta,forward) > distance*0.52 &&
         FollowCamera.clearDistance(from:player,toward:BungalowVisitTea.mintPosition,blockers:blockers,padding:0) >= distance - 0.001 {
        return .mint
      }
    }
    switch visitTea.stage {
    case .idle:
      if fixture == .kitchenTap { return .fill }
    case .offered:
      if fixture == .kitchenTap { return .fill }
      return .cancel
    case .filled:
      if fixture == .cooktop { return bungalowActivities.cooking == .ready ? .brew : nil }
      return .cancel
    case .brewing: return .cancel
    case .ready:
      if fixture == .cooktop { return .collect }
      return .cancel
    case .carrying:
      if let target = visitTea.guestID {
        if guest == target, bungalowNeighbors.people[target].visit == .visiting { return .serve(target) }
      } else { return .drink }
      return .cancel
    case .served, .drunk:
      if fixture == .kitchenTap { return .cleanup }
    }
    return nil
  }

  private var teaOccupiesCooktop: Bool {
    visitTea.stage == .brewing || visitTea.stage == .ready
  }

  var visitTeaPrompt: String? {
    guard let command = visitTeaCommand else { return nil }
    if case .cancel = command { return nil }
    return command.label
  }

  var canPutTeaAway: Bool {
    if case .cancel = visitTeaCommand { return true }
    return false
  }

  @discardableResult mutating func putTeaAway() -> Bool {
    guard canPutTeaAway else { return false }
    if let guest = visitTea.guestID { bungalowNeighbors.releaseTeaGuest(guest) }
    visitTea.reset()
    message("Tea put away")
    return true
  }

  @discardableResult mutating func performVisitTeaInteraction() -> Bool {
    guard let command = visitTeaCommand else { return false }
    var target: SIMD2<Float>?
    switch command {
    case .mint:
      target = BungalowVisitTea.mintPosition
      visitTea.collectMint()
      homePerformance.beginReach()
      message("Mint picked")
    case .offer(let guest):
      target = bungalowNeighbors.people[guest].position
      guard bungalowNeighbors.holdForTea(guest,player:scene.player.position) else { return false }
      visitTea.offer(to:guest)
      message("\(bungalowNeighbors.people[guest].name): Tea sounds lovely.",spoken:true)
      beginVisitShot(.welcome(guest))
    case .fill:
      target = BungalowActivities.Fixture.kitchenTap.point
      visitTea.fill()
      homePerformance.beginReach()
      message("Kettle filled")
    case .brew:
      target = BungalowActivities.Fixture.cooktop.point
      visitTea.brew()
      homePerformance.beginReach()
      message("Tea brewing")
    case .collect:
      target = BungalowActivities.Fixture.cooktop.point
      visitTea.collect()
      homePerformance.beginReach()
      message("Tea ready to serve")
    case .serve(let guest):
      // Face and step up to the receiving hand before extending the cup.
      guard let mark = servingMark(for:guest) else {
        message("Step closer to the guest’s free hand")
        return false
      }
      guard let reply = bungalowNeighbors.receiveTea(guest,mint:visitTea.mintCollected,player:scene.player.position) else { return false }
      visitTea.serve()
      teaServingMark = mark
      teaReachStart = 0
      homePerformance.interrupt()
      message(reply,spoken:true)
      beginVisitShot(.serve(guest))
    case .drink:
      visitTea.drink()
      homePerformance.beginSip()
      message("Enjoyed your tea")
    case .cleanup:
      target = BungalowActivities.Fixture.kitchenTap.point
      if let guest = visitTea.guestID { bungalowNeighbors.releaseTeaGuest(guest) }
      visitTea.reset()
      homePerformance.beginReach()
      message("Tea things cleaned up")
    case .cancel:
      return false
    }
    if let target {
      let delta = target - scene.player.position
      if simd_length_squared(delta) > 0.0001 {
        facing = atan2(delta.x,-delta.y)
        scene.player.heading = facing
      }
    }
    return true
  }

  private func servingMark(for index: Int) -> Pose? {
    var guest = bungalowNeighbors.people[index]
    let host = scene.player.position
    let offset = host - guest.position
    guest.heading = atan2(offset.x,-offset.y)
    guest.handReach = 1
    let palm = BungalowNeighborMotion.receivingHand(neighbor:guest).position
    let hand = SIMD2<Float>(palm.x,palm.z)
    let toward = hand - host
    // Right-palm location at contact in the authored giveCup clip, X/Z metres.
    let palmSide: Float = 0.299, palmForward: Float = 0.341
    let reach = hypot(palmSide,palmForward)
    let targetYaw = atan2(toward.x,-toward.y)
    let localYaw = atan2(palmSide,palmForward)
    // A nearby alternate stance keeps the route around furniture or a door jamb.
    for turn: Float in [0,0.22,-0.22,0.43,-0.43] {
      let ray = targetYaw + turn
      let position = hand - SIMD2(sin(ray),-cos(ray))*reach
      let segment = position - host
      let length = simd_length(segment)
      guard length < 1.55 else { continue }
      let steps = max(1, Int(ceil(length/0.09)))
      if (1...steps).allSatisfy({ clearWalk(host + segment * (Float($0)/Float(steps)),height:1.66) }) {
        return Pose(position:position,heading:ray-localYaw)
      }
    }
    return nil
  }

  private mutating func advanceTeaServingMark(_ dt: Float, jumped: Bool) -> Bool {
    guard let mark = teaServingMark else { return false }
    guard visitShot != nil, visitTea.stage == .served, homeRoutine == nil, !jumped,
          input.axes == .zero, !input.crouch, !input.squat else {
      finishTeaHandoffPresentation()
      return false
    }
    let delta = mark.position-scene.player.position
    let distance = simd_length(delta)
    if distance <= 0.015 {
      teaServingMark = nil
      facing = mark.heading
      scene.player.heading = facing
      lastWalkVelocity = .zero
      teaReachStart = visitTea.servedSeconds
      homePerformance.beginGiveCup()
      return true
    }
    let step = delta / distance * min(distance,dt*1.05)
    let next = scene.player.position + step
    guard clearWalk(next,height:1.66) else {
      finishTeaHandoffPresentation()
      return false
    }
    // Keep the chest turned toward the recipient while stepping into reach.
    let angle = mark.heading-facing
    facing += min(dt*4.5,max(-dt*4.5,atan2(sin(angle),cos(angle))))
    scene.player = Pose(position:next,heading:facing)
    lastWalkVelocity = step/dt
    homePerformance.advance(dt,velocity:lastWalkVelocity,facing:facing,crouch:0,squat:0,jumpPhase:0,interrupted:false)
    return true
  }

  var isApproachingTeaGuest: Bool { teaServingMark != nil }
  var cupReachTime: Float { isApproachingTeaGuest ? 0 : max(0,visitTea.servedSeconds-teaReachStart) }

  mutating func finishTeaHandoffPresentation() {
    if visitTea.stage == .served {
      teaServingMark = nil
      teaReachStart = -1.6
    }
  }

  private var nearestReachablePuddle: Int? {
    guard KavyaBungalow.isLayout(layout), homeRoutine == nil, homeBasinApproach == nil,
          jumpHeight == 0, crouch < 0.05, squat < 0.05, !input.crouch, !input.squat else { return nil }
    let position = scene.player.position
    let blockers = layout.pedestrianObstacles + bungalowDoors.blockers
    return hygiene.puddles.indices.filter { index in
      let target = hygiene.puddles[index].position
      let distance = simd_distance(position, target)
      return distance <= 1.3 && (distance < 0.01 || FollowCamera.clearDistance(
        from: position, toward: target, blockers: blockers, padding: 0) >= distance - 0.001)
    }.min { simd_distance_squared(position, hygiene.puddles[$0].position) < simd_distance_squared(position, hygiene.puddles[$1].position) }
  }

  var canCleanNearestPuddle: Bool { nearestReachablePuddle != nil }

  @discardableResult mutating func cleanNearestPuddle() -> Bool {
    guard let index = nearestReachablePuddle else { return false }
    hygiene.removePuddle(at: index)
    message("Wet spot cleaned")
    return true
  }

  var canRefreshWetClothes: Bool {
    guard KavyaBungalow.isLayout(layout), homeRoutine == nil, homeBasinApproach == nil,
          jumpHeight == 0, crouch < 0.05, squat < 0.05, !input.crouch, !input.squat,
          hygiene.isWornWet(homeAppearance) else { return false }
    return BungalowActivities.candidate(player: scene.player.position, yaw: yaw, doors: bungalowDoors) == .wardrobe
  }

  @discardableResult mutating func refreshWetClothes() -> Bool {
    guard canRefreshWetClothes else { return false }
    hygiene.refreshWornClothes(homeAppearance)
    message("Changed into dry clothes")
    return true
  }

  var homeActions: [HomeActionOption] {
    guard KavyaBungalow.isLayout(layout) else { return [] }
    if let homeRoutine {
      var options = [HomeActionOption(id: .exit, title: homeRoutine.action.exitTitle, enabled: homeRoutine.phase != .exit)]
      if homeRoutine.action != .emergencyRelief && hygiene.urge >= BungalowHygiene.emergencyThreshold && !pendingEmergencyRelief {
        options.append(HomeActionOption(id:.emergencyRelief,title:HomeAction.emergencyRelief.title,enabled:true))
      }
      return options
    }
    let blockers = layout.pedestrianObstacles + bungalowDoors.blockers
    return HomeAction.allCases.filter { $0 != .exit }.map { action in
      let allowed = stationaryPose.isNeutral && !bungalowPickup.held && !bungalowPickup.changing && !scene.driving && transfer == nil && jumpHeight == 0 && homeBasinApproach == nil
        && crouch < 0.05 && squat < 0.05 && !input.crouch && !input.squat
        && (action != .eatFood || bungalowActivities.cooking == .cooked)
        && (action != .cookFood || (bungalowActivities.cooking == .ready && !teaOccupiesCooktop))
      let distance = simd_distance(scene.player.position, action.stance)
      let clear: Bool
      if action == .emergencyRelief {
        clear = hygiene.urge >= BungalowHygiene.emergencyThreshold && !pendingEmergencyRelief
      } else if action == .swim {
        clear = allowed && accessiblePoolAccess(blockers: blockers) != nil
      } else {
        // The bed's sit stance is at its center-front; allow a longer,
        // unobstructed approach from the bedroom doorway.
        let reach: Float = action == .sitBed ? 2.8 : 1.8
        clear = allowed && distance <= reach && FollowCamera.clearDistance(
          from: scene.player.position, toward: action.stance, blockers: blockers, padding: 0.28) >= distance - 0.001
      }
      return HomeActionOption(id: action, title: action.title, enabled: clear)
    }
  }

  private func accessiblePoolAccess(blockers: [Bounds]) -> PoolAccess? {
    let position = scene.player.position
    return PoolAccess.candidates(near: position).filter { candidate in
      let distance = simd_distance(position, candidate.entry)
      return distance <= 1.8 && FollowCamera.clearDistance(from: position, toward: candidate.entry,
        blockers: blockers, padding: 0.28) >= distance - 0.001
    }.min { simd_distance_squared(position, $0.entry) < simd_distance_squared(position, $1.entry) }
  }

  mutating func performHomeAction(_ action: HomeAction) {
    if action == .emergencyRelief {
      guard homeActions.contains(where: { $0.id == action && $0.enabled }) else { return }
      pendingEmergencyRelief = true
      stationaryPose.returnToStanding()
      // Suppress already-held keys, including sprint, so a request does not
      // immediately cancel its own approach. A fresh press can still cancel.
      input.clear(keepingModifiers: true)
      input.control = false
      homeBasinApproach = nil
      if homeRoutine != nil { requestHomeExit() }
      else { homePerformance.interrupt() }
      message("Relief queued · preparing")
      startPendingEmergencyReliefIfReady()
      return
    }
    if action == .exit {
      requestHomeExit()
      return
    }
    guard homeActions.contains(where: { $0.id == action && $0.enabled }) else { return }
    let pool: PoolAccess?
    if action == .swim {
      pool = accessiblePoolAccess(blockers: layout.pedestrianObstacles + bungalowDoors.blockers)
      guard pool != nil else { return }
    } else {
      pool = nil
    }
    // A held movement key before activation must not immediately cancel the
    // approach. Releasing and pressing it again remains an explicit cancel.
    input.clear(keepingModifiers: true)
    homePerformance.interrupt()
    homeRoutine = HomeRoutine(action: action, pool: pool,
                              reliefPosition: action == .emergencyRelief ? scene.player.position : nil,
                              reliefHeading: action == .emergencyRelief ? facing : nil)
  }

  private mutating func startPendingEmergencyReliefIfReady() {
    guard pendingEmergencyRelief else { return }
    if hygiene.urge < BungalowHygiene.emergencyThreshold {
      pendingEmergencyRelief = false
      message("Relief no longer needed")
      return
    }
    guard homeRoutine == nil, stationaryPose.isNeutral, !scene.driving, transfer == nil,
          jumpHeight == 0, crouch < 0.05, squat < 0.05, !input.crouch, !input.squat,
          clearWalk(scene.player.position, height: 1.66) else { return }
    pendingEmergencyRelief = false
    input.clear(keepingModifiers:true)
    lastWalkVelocity = .zero
    homePerformance.interrupt()
    homeRoutine = HomeRoutine(action:.emergencyRelief, reliefPosition:scene.player.position, reliefHeading:facing)
    message("Relief started")
  }

  private mutating func requestHomeExit() {
    guard var routine = homeRoutine, routine.phase != .exit else { return }
    if routine.phase == .approach {
      homeRoutine = nil
      homePerformance.endHousehold()
      homePoseOffset = .zero
      return
    }
    if routine.action == .shower && routine.ownsWater && bungalowActivities.showerOn {
      bungalowActivities.use(.shower)
      routine.ownsWater = false
    }
    if routine.phase == .active, routine.reliefElapsed > 0, !routine.reliefCompleted,
       routine.action == .emergencyRelief || routine.action == .useToilet {
      hygiene.completeRelief(at:reliefLandingPosition, toilet:routine.action == .useToilet,
                             fraction:routine.reliefElapsed / BungalowHygiene.reliefSeconds)
    }
    routine.garmentExitProgress = routine.phase == .enter ? min(1, routine.elapsed / routine.transitionDuration) : 1
    routine.swimmingExitReturn = routine.action == .swim && routine.phase == .active
    routine.exitOffset = homePoseOffset
    routine.poolExitStart = scene.player.position
    routine.exitClipTime = min(homePerformance.time, routine.transitionDuration)
    routine.exitDuration = routine.phase == .enter ? max(0.05, routine.elapsed) : routine.transitionDuration
    routine.phase = .exit
    routine.elapsed = 0
    homeRoutine = routine
  }

  private mutating func finishHomeRoutine(_ routine: HomeRoutine) {
    if routine.action == .washDishes && routine.ownsWater && bungalowActivities.kitchenTapOn {
      bungalowActivities.use(.kitchenTap)
    }
    if routine.action == .shower && routine.ownsWater && bungalowActivities.showerOn {
      bungalowActivities.use(.shower)
    }
    if routine.action == .cookFood && bungalowActivities.cooking == .heating {
      bungalowActivities.use(.cooktop)
    }
    homeRoutine = nil
    hygieneGarmentDynamics.reset()
    homePoseOffset = .zero
    homePerformance.endHousehold()
    lastWalkVelocity = .zero
    startPendingEmergencyReliefIfReady()
  }

  private func clearPoolStep(_ point: SIMD2<Float>) -> Bool {
    guard layout.footprint.contains(point, margin: -0.28) else { return false }
    let blockers = layout.pedestrianObstacles.filter { !KavyaBungalow.poolEdge.contains($0) }
    return !blockers.contains { $0.contains(point, margin: 0.28) }
      && !bungalowDoors.blockers.contains { $0.contains(point, margin: 0.28) }
  }

  /// Advances an in-progress home action. Approaches use the same collision
  /// checks as walking. Pool boundary traversal uses the selected entry.
  private mutating func advanceHomeRoutine(_ dt: Float, jumpPressed: Bool) -> Bool {
    guard var routine = homeRoutine else { return false }
    let movementRequested = input.axes != .zero || input.turn != 0 || input.crouch || input.squat || jumpPressed
    if input.interact {
      input.interact = false
      requestHomeExit()
      guard let next = homeRoutine else { return false }
      routine = next
    }
    if movementRequested && routine.action != .swim && routine.phase != .exit {
      requestHomeExit()
      guard let next = homeRoutine else { return false }
      routine = next
    }
    if routine.phase == .approach {
      let delta = routine.stance - scene.player.position
      if simd_length(delta) < 0.01 {
        routine.phase = .enter
        routine.elapsed = 0
        facing = routine.heading
        scene.player.heading = facing
        if routine.action == .useToilet || routine.action == .emergencyRelief || routine.action == .shower {
          let hasUpper = routine.action == .shower && [BungalowAppearance.Layer.outerTop,.innerTop].contains { homeAppearance.isVisible($0) }
          let lowerLayers: [BungalowAppearance.Layer] = routine.action == .shower
            ? [.outerBottom,.innerBottom,.footwear] : [.outerBottom,.innerBottom]
          let hasLower = lowerLayers.contains { homeAppearance.isVisible($0) }
          routine.dressing = hasUpper ? (hasLower ? .all : .upper) : (hasLower ? .lower : nil)
          if routine.action == .shower {
            let right = SIMD2<Float>(-cos(facing), -sin(facing))
            let forward = SIMD2<Float>(sin(facing), -cos(facing))
            let origin = scene.player.position
            routine.garmentDrop = [right,-right,forward,-forward].map { origin + $0 * 0.65 }
              .first { clearWalk($0,height:1.66) }
          }
        }
        if let clip = routine.action.clip { homePerformance.beginHousehold(clip) }
        if routine.action == .washDishes && !bungalowActivities.kitchenTapOn {
          bungalowActivities.use(.kitchenTap); routine.ownsWater = true
        }
        if routine.action == .cookFood && bungalowActivities.cooking == .ready {
          bungalowActivities.use(.cooktop)
        }
      } else {
        let step = delta / max(dt, simd_length(delta) / 0.9) * dt
        let next = scene.player.position + step
        guard clearWalk(next, height: 1.66) else {
          finishHomeRoutine(routine)
          message("Approach blocked · Move clear and try again")
          return false
        }
        facing = atan2(step.x, -step.y)
        scene.player = Pose(position: next, heading: facing)
        homePerformance.advance(dt, velocity: step / dt, facing: facing,
                                crouch: 0, squat: 0, jumpPhase: 0, interrupted: false)
        homeRoutine = routine
        return true
      }
    }
    if (routine.action == .useToilet || routine.action == .emergencyRelief),
       routine.phase == .active, !routine.reliefCompleted {
      routine.reliefElapsed += dt
      if routine.reliefElapsed >= BungalowHygiene.reliefSeconds {
        hygiene.completeRelief(at: reliefLandingPosition, toilet: routine.action == .useToilet)
        routine.reliefCompleted = true
        routine.garmentExitProgress = 1
        routine.phase = .exit
        routine.elapsed = 0
        routine.exitOffset = homePoseOffset
        routine.exitDuration = routine.transitionDuration
        routine.exitClipTime = min(homePerformance.time, routine.transitionDuration)
        message("Finished")
      }
    }
    if routine.phase == .enter {
      routine.elapsed = min(routine.transitionDuration, routine.elapsed + dt)
      let progress = routine.elapsed / routine.transitionDuration
      if routine.action == .swim {
        let next = routine.stance + (routine.poolLanding - routine.stance) * progress
        guard clearPoolStep(next) else {
          // The entry corridor has no other obstacle; stay at the last safe position.
          routine.exitDuration = max(0.05, routine.elapsed)
          routine.phase = .exit; routine.elapsed = 0; routine.swimmingExitReturn = false
          routine.exitOffset = homePoseOffset
          routine.poolExitStart = scene.player.position
          routine.exitClipTime = homePerformance.time
          homeRoutine = routine
          return true
        }
        scene.player.position = next
        homePoseOffset = [0,-0.7*progress,0]
      } else {
        let seated = routine.action == .sitSofa || routine.action == .sitSofaRelaxed || routine.action == .sitBed
        let blend = seated ? progress * progress * (3 - 2 * progress) : progress
        homePoseOffset = routine.action.poseOffset * blend
      }
      if progress >= 1 {
        routine.phase = .active; routine.elapsed = 0
        if routine.action == .shower && !bungalowActivities.showerOn {
          bungalowActivities.use(.shower); routine.ownsWater = true
        }
      }
    } else if routine.phase == .active {
      routine.elapsed += dt
      if routine.action == .swim {
        let forward = SIMD2<Float>(sin(yaw), -cos(yaw))
        let right = SIMD2<Float>(-forward.y, forward.x)
        let axes = input.axes
        let wish = (forward * axes.y + right * axes.x) / max(1, simd_length(axes))
        let candidate = simd_clamp(scene.player.position + wish * (1.2 * dt),
                                   HomeRoutine.poolBounds.lower, HomeRoutine.poolBounds.upper)
        if clearPoolStep(candidate) { scene.player.position = candidate }
        if wish != .zero {
          facing = atan2(wish.x, -wish.y)
          scene.player.heading = facing
        }
      }
      if routine.action == .cookFood && bungalowActivities.cooking == .cooked {
        routine.phase = .exit; routine.elapsed = 0; routine.exitOffset = homePoseOffset
        routine.exitDuration = routine.transitionDuration
        routine.exitClipTime = min(homePerformance.time, routine.transitionDuration)
      }
      if routine.action == .eatFood && routine.elapsed >= 3 {
        bungalowActivities.consumeCookedFood()
        routine.phase = .exit; routine.elapsed = 0; routine.exitOffset = homePoseOffset
        routine.exitDuration = routine.transitionDuration
        routine.exitClipTime = min(homePerformance.time, routine.transitionDuration)
      }
    } else if routine.phase == .exit {
      if routine.action == .swim && routine.swimmingExitReturn {
        let delta = routine.poolLanding - scene.player.position
        if simd_length(delta) < 0.01 {
          routine.swimmingExitReturn = false
          routine.elapsed = 0
          routine.poolExitStart = scene.player.position
        } else {
          let next = scene.player.position + delta / max(dt, simd_length(delta) / 1.2) * dt
          guard clearPoolStep(next) else { homeRoutine = routine; return true }
          scene.player.position = next
        }
      } else {
        routine.elapsed = min(routine.exitDuration, routine.elapsed + dt)
        let progress = routine.elapsed / routine.exitDuration
        if routine.action == .swim {
          let next = routine.poolExitStart + (routine.stance - routine.poolExitStart) * progress
          guard clearPoolStep(next) else { homeRoutine = routine; return true }
          scene.player.position = next
          homePoseOffset = routine.exitOffset * (1-progress)
        } else {
          let seated = routine.action == .sitSofa || routine.action == .sitSofaRelaxed || routine.action == .sitBed
          if seated {
            // Match the reversed clip's own phase, including early cancellation.
            let phase = min(1, max(0, routine.exitClipTime / routine.transitionDuration * (1-progress)))
            homePoseOffset = routine.action.poseOffset * (phase * phase * (3 - 2 * phase))
          } else {
            homePoseOffset = routine.exitOffset * (1-progress)
          }
        }
        if progress >= 1 {
          finishHomeRoutine(routine)
          return true
        }
      }
    }
    lastWalkVelocity = .zero
    homePerformance.advance(dt, velocity: .zero, facing: facing, crouch: 0,
                            squat: 0, jumpPhase: 0, interrupted: false)
    if routine.phase == .exit && routine.action != .swim {
      homePerformance.sampleHousehold(at: routine.exitClipTime * (1 - routine.elapsed / routine.exitDuration))
    }
    homeRoutine = routine
    if routine.action == .shower {
      var garmentTargets: [BungalowAppearance.Layer: Float] = [:]
      for layer in BungalowAppearance.Layer.allCases { garmentTargets[layer] = hygieneGarmentProgress(layer) }
      hygieneGarmentDynamics.advance(dt, targets: garmentTargets)
    }
    return true
  }

  enum Interaction {
    case bungalowDoor(BungalowDoors.Room, opening: Bool)
    case bungalowFixture(BungalowActivities.Fixture, action: String)
    case bungalowNeighbor(Int, name: String, canInvite: Bool)
    case greet(QuarterAdult)
    case greetRegional(Int)
    case packChai, giveChai
    case greetHousehold(id: String, name: String)
    case patilBlind(lower: Bool)
    case enter
    case leave(SIMD2<Float>)
    case unavailable(String)
    var prompt: String? {
      switch self {
      case .bungalowDoor(let room, let opening): "E · \(opening ? "Open" : "Close") \(room.name) door"
      case .bungalowFixture(_, let action): "E · \(action)"
      case .bungalowNeighbor(_, let name, let canInvite): "E · Talk to \(name)" + (canInvite ? " · I invite" : "")
      case .packChai: "E · Pack chai for Idris · Start The Last Launch"
      case .giveChai: "E · Give Idris the chai"
      case .greetRegional(let i): "E · Greet \(RegionalResident.roster[i].name) · \(RegionalResident.roster[i].job)"
      case .patilBlind(let lower): lower ? "E · Lower blind" : "E · Raise blind"
      case .greetHousehold(_, let name): "E · Greet \(name)"
      case .greet(let adult): "E · Greet \(adult.name)"
      case .enter: "E · Enter hatchback"
      case .leave: "E · Leave hatchback"
      case .unavailable: nil
      }
    }
  }
  private static let sellerReach: Float = 2.35
  private var householdCandidate: HouseholdLife.Actor? {
    guard !scene.driving, transfer == nil, jumpHeight == 0,
      simd_length_squared(lastWalkVelocity) < 7 else { return nil }
    let player = scene.player.position
    return householdLife.local.filter { actor in
      let person = actor.routine.person
      guard !(person.usesTeaPerformance && devAtWork),
        time >= (householdGreetingAfter[person.id] ?? 0) else { return false }
      let distance = simd_distance(player, actor.pose.point)
      let atAssignedCounter: Bool
      if actor.pose.activity == .atWork, let workplace = person.workplace {
        if let region = RegionalShops.shop(at:player), region.id == workplace {
          atAssignedCounter = region.interior.bounds.contains(player)
            && simd_distance(region.seller, actor.pose.point) < 0.45
            && simd_distance(region.shopper, player) < 1.0
        } else {
          let shop = CityInteriors.room(at: player)
          atAssignedCounter = shop?.id == workplace
            && shop?.id == CityInteriors.room(at: actor.pose.point)?.id
            && shop?.seller.map { simd_distance($0, actor.pose.point) < 0.45 } == true
            && shop?.shopper.map { simd_distance($0, player) < 1.0 } == true
        }
      } else {
        atAssignedCounter = false
      }
      let reach: Float = atAssignedCounter ? Self.sellerReach : 1.7
      guard distance < reach,
        seesPlayer(at: actor.pose.point, heading: actor.pose.heading, range: reach) else { return false }
      // A seller can talk across a nearby counter; others need a clear short ray.
      return atAssignedCounter || FollowCamera.clearDistance(from: actor.pose.point, toward: player,
        blockers: [Self.serviceCounter], padding: 0.035) >= distance - 0.01
    }.min { simd_distance_squared($0.pose.point, player) < simd_distance_squared($1.pose.point, player) }
  }

  private var driverDoor: SIMD2<Float> {
    let car = scene.car
    return car.position + SIMD2(-car.forward.y, car.forward.x) * 1.48
  }
  private func carBlocksExchange(to end: SIMD2<Float>) -> Bool {
    let car = scene.car, half = CityCircuit.extent(car.forward)
    let box = Bounds(car.position-half,car.position+half)
    let p = scene.player.position
    return FollowCamera.clearDistance(from:p,toward:end,blockers:[box],padding:0.28)
      < simd_distance(p,end)-0.001
  }

  var parkedCarApproach: SIMD2<Float>? {
    guard !scene.driving, transfer == nil, clearWalk(driverDoor, height:1.66) else { return nil }
    return driverDoor
  }

  var interaction: Interaction {
    if KavyaBungalow.isLayout(layout) {
      guard stationaryPose.isNeutral, transfer == nil, jumpHeight == 0, homeBasinApproach == nil, homeRoutine == nil else { return .unavailable("") }
      let player = scene.player.position
      let door = bungalowDoors.candidate(player: player, facing: yaw)
      let neighbor = bungalowNeighbors.candidate(player:player,yaw:yaw,blockers:layout.pedestrianObstacles + bungalowDoors.blockers)
      if let neighbor, door.map({ simd_distance_squared(player,bungalowNeighbors.people[neighbor].position) < simd_distance_squared(player,$0.threshold) }) ?? true {
        return .bungalowNeighbor(neighbor,name:bungalowNeighbors.people[neighbor].name,canInvite:bungalowNeighbors.canInvite(neighbor))
      }
      if let fixture = BungalowActivities.candidate(player: player, yaw: yaw, doors: bungalowDoors),
         door.map({ simd_distance_squared(player, fixture.point) < simd_distance_squared(player, $0.threshold) }) ?? true {
        if fixture == .cooktop && teaOccupiesCooktop { return .unavailable("") }
        guard let action = bungalowActivities.action(for: fixture) else { return .unavailable("") }
        return .bungalowFixture(fixture, action: action)
      }
      if let door { return .bungalowDoor(door, opening: bungalowDoors.nextActionOpens(door)) }
      return .unavailable("")
    }
    guard transfer == nil && jumpHeight == 0 else { return .unavailable("") }
    if !scene.driving, layout.footprint.contains(PatilWindow.center),
       PatilWindow.reachable(from:scene.player.position,facing:Pose(position:.zero,heading:yaw).forward) {
      return .patilBlind(lower:!blindDown)
    }
    if offersDelivery { return .packChai }
    if !scene.driving, let i = regionalLife.eligible {
      if i == 0 && chaiExchange != nil { return .unavailable("") }
      if i == 0 && harbourRun.stage == .delivering,
         let actor = regionalLife.local.first(where:{ $0.index == i }) {
        guard phonePoseWeight <= 0.001 else { return .unavailable("Lower the phone to pass the flask") }
        guard !input.crouch, !input.squat, squat < 0.05, crouch < 0.05 else {
          return .unavailable("Stand up to pass the flask")
        }
        let delta = actor.pose.position-scene.player.position
        guard simd_length(delta) >= 0.52 else { return .unavailable("Give Idris a little room") }
        guard FollowCamera.clearDistance(from:scene.player.position,toward:actor.pose.position,
            blockers:layout.pedestrianObstacles,padding:0.26) >= simd_length(delta)-0.001,
              !carBlocksExchange(to:actor.pose.position) else { return .unavailable("Meet Idris on the open quay") }
        return .giveChai
      }
      return .greetRegional(i)
    }
    if canGreetDev { return .greet(.dev) }
    if let actor = householdCandidate {
      return .greetHousehold(id: actor.routine.person.id, name: actor.routine.person.name)
    }
    if let neighbor = walkers.filter({
      available($0.adult) && seesPlayer(at: $0.position, heading: $0.heading, range: 1.85)
    })
    .min(by: {
      simd_distance_squared($0.position, scene.player.position)
        < simd_distance_squared($1.position, scene.player.position)
    }) {
      return .greet(neighbor.adult)
    }
    let car = scene.car
    let side = SIMD2(-car.forward.y, car.forward.x)
    let door = driverDoor
    if scene.driving {
      guard abs(scene.speed) < 0.4 else { return .unavailable("Stop before getting out") }
      guard
        FollowCamera.clearDistance(
          from: car.position, toward: door,
          blockers: layout.pedestrianObstacles, padding: 0.28) >= 1.479,
        clearWalk(door, height: 1.66)
      else { return .unavailable("Driver’s door is obstructed") }
      if avenue.blockingTransfer(car:car,outside:door) { return .unavailable("Wait for passing traffic") }
      return .leave(door)
    }
    let p = scene.player.position
    let span = simd_distance(p, car.position)
    guard span < 2.7 else { return .unavailable("Move closer to the car") }
    guard
      FollowCamera.clearDistance(
        from: p, toward: car.position, blockers: layout.pedestrianObstacles) >= span - 0.001
    else { return .unavailable("Move into view of the car") }
    let offset = p - car.position
    guard clearWalk(door, height: 1.66),
      clearWalk(door + car.forward * simd_dot(offset, car.forward), height: 1.66),
      simd_dot(offset, side) >= 0 || abs(simd_dot(offset, car.forward)) >= 2.17
    else { return .unavailable("Approach the driver’s door") }
    if avenue.blockingTransfer(car:car,outside:p) { return .unavailable("Wait for passing traffic") }
    return .enter
  }
  var focusedBungalowNeighbor: Int? {
    guard physicsFailure == nil, visitShot == nil, case .bungalowNeighbor(let index, _, _) = interaction else { return nil }
    return index
  }

  var bungalowRelationshipLabel: String? {
    guard let index = focusedBungalowNeighbor else { return nil }
    let person = bungalowNeighbors.people[index]
    let record = bungalowNeighbors.history[person.id]
    return person.name + " · " + record.relationship.rawValue + (record.takingSpace ? " · Taking space" : "")
  }

  func bungalowConversationChoices(for index: Int) -> [BungalowSocialHistory.Choice] {
    guard focusedBungalowNeighbor == index else { return [] }
    let person = bungalowNeighbors.people[index]
    return bungalowNeighbors.history.choices(for: person.id, visiting: person.visit == .visiting)
  }

  @discardableResult mutating func bungalowConversation(with index: Int,
      choice: BungalowSocialHistory.Choice) -> Bool {
    guard bungalowConversationChoices(for: index).contains(choice) else { return false }
    return replyToBungalowConversation(with: index, choice: choice)
  }

  @discardableResult mutating func bungalowConversation(with index: Int, typed line: String) -> Bool {
    guard line.utf8.prefix(513).count <= 512, line.count <= 180,
          line.rangeOfCharacter(from: .controlCharacters) == nil,
          !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    guard focusedBungalowNeighbor == index else { return false }
    let choice = BungalowSocialHistory.typedChoice(for: line, outfit: bungalowNeighbors.people[index].outfit)
      .flatMap { bungalowConversationChoices(for: index).contains($0) ? $0 : nil }
    return replyToBungalowConversation(with: index, choice: choice, typed: line)
  }

  private mutating func replyToBungalowConversation(with index: Int,
      choice: BungalowSocialHistory.Choice?, typed: String? = nil) -> Bool {
    guard focusedBungalowNeighbor == index else { return false }
    let id = bungalowNeighbors.people[index].id
    if let choice, let conflict = bungalowNeighbors.history.agreementConflict(for: choice, with: id) {
      message(conflict)
      eventTime = 6
      return true
    }
    let reply = bungalowNeighbors.respond(choice, to: index, player: scene.player.position, typed: typed)
    if choice == .takeSpace || choice == .breakUp, visitTea.guestID == index {
      bungalowNeighbors.releaseTeaGuest(index)
      if visitTea.stage != .served { visitTea.reset() }
    }
    message(typed.map { "Kavya: \($0)\n" + reply } ?? reply, spoken: true)
    eventTime = typed == nil ? 6 : 9
    return true
  }

  @discardableResult mutating func inviteBungalowNeighbor(_ index: Int) -> Bool {
    guard case .bungalowNeighbor(let candidate, _, _) = interaction, candidate == index,
          let line = bungalowNeighbors.invite(index) else { return false }
    let id = bungalowNeighbors.people[index].id
    let extra = bungalowCouple.invitationLine(for: id)
    message(extra.map { id.rawValue + ": " + $0 } ?? line, spoken: true)
    return true
  }

  private mutating func interact() {
    if homeBasinApproach != nil {
      homeBasinApproach = nil
      return
    }
    switch interaction {
    case .bungalowNeighbor(let index, _, _):
      if let line = bungalowNeighbors.talk(index,player:scene.player.position) {
        let delta = bungalowNeighbors.people[index].position - scene.player.position
        facing = atan2(delta.x,-delta.y)
        scene.player.heading = facing
        message(line,spoken:true)
      }
      else { message("Give your neighbor a moment before continuing.") }
    case .bungalowDoor(let room, let opening):
      let delta = room.threshold - scene.player.position
      facing = atan2(delta.x, -delta.y)
      scene.player.heading = facing
      homePerformance.beginDoor(room, opening: opening, player: scene.player.position,
                                progress: bungalowDoors.progress(room))
      bungalowDoors.toggle(room)
    case .bungalowFixture(let fixture, _):
      if fixture == .basin {
        guard clearWalk(HomeBasinApproach.stance, height: 1.66) else {
          message("Move clear of the basin and try again")
          return
        }
        homePerformance.interrupt()
        homeBasinApproach = HomeBasinApproach()
      } else {
        let delta = fixture.point - scene.player.position
        facing = atan2(delta.x, -delta.y)
        scene.player.heading = facing
        homePerformance.beginReach()
        bungalowActivities.use(fixture)
      }
    case .patilBlind(let lower):
      blindDown = lower
      message(lower ? "Blind lowered" : "Blind raised")
    case .unavailable(let reason):
      if !reason.isEmpty { message(reason) }
    case .packChai:
      harbourRun.accept()
      teaFill = 0
      message(devAtWork ? "Dev: Take this to Idris at Sagar. His crew’s been out all night."
        : "Chai packed for Idris and the night crew at Sagar.", spoken: devAtWork)
    case .giveChai:
      guard chaiExchange == nil, regionalLife.eligible == 0,
            let rigger = regionalLife.local.first(where:{ $0.index == 0 }),
            let exchange = ChaiExchange(from:scene.player.position,to:rigger.pose.position,at:time)
      else { return }
      chaiExchange = exchange
      regionalLife.takeChai(at:time)
      lookAtSpeaker(exchange.customer,eyeHeight:RegionalResident.roster[0].eyeHeight,
                    duration:ChaiExchange.transfer,resident:0)
      message("Pass the flask to Idris · Stay close until he takes it")
    case .greetRegional:
      guard let i = regionalLife.eligible else { return }
      let reply = regionalLife.greet(i, time: time, rain: weather.seed == nil ? 0 : weather.rain)
      let responseDuration = regionalLife.encounters[i].pause-time
      startGreetingGesture(idrisDuration:i == 0 ? max(0,responseDuration-0.40) : 0)
      if let actor = regionalLife.local.first(where: { $0.index == i }) {
        lookAtSpeaker(actor.pose.position, eyeHeight: RegionalResident.roster[i].eyeHeight,
                      duration: regionalLife.encounters[i].pause - time, resident: i)
      }
      message(reply, spoken: true)
    case .greetHousehold(let id, _):
      guard let actor = householdLife.local.first(where: { $0.routine.person.id == id }) else { return }
      let returning = householdGreetingAfter[id] != nil
      householdGreetingAfter[id] = time + 8
      startGreetingGesture()
      let person = actor.routine.person
      let eyeHeight = person.usesTeaPerformance ? QuarterAdult.dev.eyeHeight
        : RegionalResident.roster[person.appearance.rawValue].eyeHeight
      lookAtSpeaker(actor.pose.point, eyeHeight: eyeHeight, duration: 2.8,
                    household: weather.seed != nil && !person.usesTeaPerformance ? id : nil)
      let reply = returning && weather.seed != nil
        ? actor.followUp(daylightSeconds: daylightSeconds, rain: weather.rain) : actor.greeting
      message(reply, spoken: true)
    case .greet(let adult):
      greet(adult)
      startGreetingGesture()
    case .leave(let point):
      gestureStarted = nil
      kavyaGreetingWeight = 0
      idrisGreetingWeight = 0
      scene.player = Pose(position: point, heading: scene.car.heading)
      transfer = DriverTransfer(entering: false, outside: point, heading: facing)
      scene.driving = false
      scene.speed = 0
      lastWalkVelocity = .zero
      if regionalMovement { regionalGaitResponse = DampedResponse3(); stride = 0; gaitBlend = 0; regionalTurnWeight = 0 }
      facing = scene.car.heading
      yaw = facing
      input.clear()
      brakeLights = false
      directionDelay = 0
      pitchLoad = 0
      rollLoad = 0
      message("On foot")
    case .enter:
      gestureStarted = nil
      kavyaGreetingWeight = 0
      idrisGreetingWeight = 0
      let entry = DriverEntry(
        car: scene.car, outside: scene.player.position, facing: facing, yaw: yaw)
      transfer = DriverTransfer(
        entering: true, outside: scene.player.position, heading: facing, entry: entry)
      scene.driving = true
      scene.speed = 0
      lastWalkVelocity = .zero
      if regionalMovement { regionalGaitResponse = DampedResponse3(); stride = 0; gaitBlend = 0; regionalTurnWeight = 0 }
      crouch = 0
      upperBody = QuarterUpperBody()
      greetingEyes = GreetingEyes()
      replyEyes = GreetingEyes()
      replyingResident = nil
      greetingLook = nil
      leftPlant = nil
      rightPlant = nil
      squat = 0
      landingRecovery = 0
      input.clear()
      message("Driving")
    }
  }
  private mutating func preparePhysics() {
    guard physicsWorld != nil else { return }
    if !isKnownUniquelyReferenced(&physicsWorld) {
      do { physicsWorld = try physicsWorld!.clone() }
      catch {
        physicsFailure = "Experimental physics snapshot failed: \(error)"
        event = physicsFailure!
        eventTime = 1.6
        physicsWorld = nil
      }
    }
  }

  private mutating func stepPhysics(_ dt: Float) {
    guard let physicsWorld else { return }
    do {
      let transform = try physicsWorld.step(player: scene.player.position,
                                             driving: scene.driving || transfer != nil,
                                             jumpHeight: jumpHeight, seconds: dt)
      var candidateCrate = physicsCrate
      candidateCrate.position = transform.position
      candidateCrate.orientation = simd_quatf(vector: transform.rotation)
      guard !Self.crateSweepTouchesCar(from: physicsCrate, to: candidateCrate, car: scene.car)
      else { throw QuarterPhysicsWorld.Failure.carContact }
      if !scene.driving && transfer == nil {
        // A crate may move into the walker after its input cast. Resolve any
        // contact at the new transform without crossing static game blockers.
        for _ in 0..<3 {
          guard let overlap = try physicsWorld.overlap() else { break }
          let normal = SIMD2(overlap.normal.x, overlap.normal.z)
          let lengthSquared = simd_length_squared(normal)
          guard overlap.body == physicsWorld.crate, overlap.depth <= 1
          else { throw PhysicsError.simulationFailed }
          guard lengthSquared > 0.04 else { throw QuarterPhysicsWorld.Failure.unsupportedVerticalContact }
          let correction = normal * ((overlap.depth + 0.002) / lengthSquared)
          let candidate = scene.player.position + correction
          let height = 1.66 - 0.295 * crouch + jumpHeight
          guard QuarterPhysicsWorld.correctionIsClear(from: scene.player.position, to: candidate,
                    clear: { clearWalk($0, height: height, clearance: 0.006) })
          else { throw QuarterPhysicsWorld.Failure.correctionBlocked }
          scene.player.position = candidate
          lastWalkVelocity = .zero
          try physicsWorld.repositionWalker(candidate, jumpHeight: jumpHeight)
        }
        guard try physicsWorld.overlap() == nil else { throw PhysicsError.simulationFailed }
      }
      // Publish only after the complete update and contact checks succeed.
      physicsCrate = candidateCrate
    } catch {
      physicsFailure = "Experimental physics update failed: \(error)"
      event = physicsFailure!
      eventTime = 1.6
      self.physicsWorld = nil
    }
  }

  private mutating func tick(_ dt: Float) {
    bungalowPickup.advance(dt,interrupted:input.axes != .zero || input.turn != 0 || input.crouch || input.squat || input.jump || homeRoutine != nil || visitShot != nil)
    if wardrobeDressing != nil {
      if input.axes != .zero || input.turn != 0 || input.crouch || input.squat || homeRoutine != nil {
        wardrobeDressing = nil
      } else {
        wardrobeDressing?.advance(dt)
        if wardrobeDressing?.complete == true { wardrobeDressing = nil }
      }
    }
    advanceVisitShot(dt)
    defer { suppressPendingGlance = false }
    if input.reset {
      var keys = input
      keys.clear()
      let view = shoulderView
      let relationships = bungalowNeighbors.history
      let evening = bungalowEveningProgress
      let next = restartCount + 1
      let forecast = weather.seed
      self = QuarterSession(layout, phoneAvailable: phoneAvailable, experimentalPhysics: experimentalPhysics)
      if let forecast { weather = QuarterWeather(seed: forecast) }
      shoulderView = view
      bungalowNeighbors.history = relationships
      bungalowEveningProgress = evening
      restartCount = next
      input = keys
      message("Route restarted")
      return
    }
    if KavyaBungalow.isLayout(layout) {
      startPendingEmergencyReliefIfReady()
      let reliefStarted = homeRoutine.map {
        ($0.action == .useToilet || $0.action == .emergencyRelief)
          && (($0.phase == .enter || $0.phase == .active)
            || ($0.action == .emergencyRelief && $0.phase == .approach)
            || ($0.phase == .exit && $0.reliefCompleted))
      } ?? false
      if hygiene.advance(dt, reliefStarted: reliefStarted, position: scene.player.position, appearance: homeAppearance,
                         running: (input.shift || input.option || input.jog) && input.axes != .zero
                           && simd_length_squared(lastWalkVelocity) > 1.44 && homeRoutine == nil) {
        message(hygiene.isWornWet(homeAppearance) ? "Accident · Clothes and floor are wet" : "Accident · Wet spot on floor")
      }
      bungalowActivities.advance(dt)
      if let blocked = bungalowDoors.advance(dt, player: scene.player.position) {
        homePerformance.doorBlocked(blocked)
        message("\(blocked.name.capitalized) door blocked · Move clear, then press E")
      }
    }
    wardrobeDisplay?.advance(dt, player: scene.player.position, velocity: lastWalkVelocity,
                             facing: facing, chestHeight: 1.38 - 0.295 * crouch - 0.4 * squat + jumpHeight)
    preparePhysics()
    defer { stepPhysics(dt) }
    if input.changeView {
      suppressPendingGlance = true
      greetingLook = nil
      input.changeView = false
      if !scene.driving && transfer == nil { shoulderView.toggle() }
    }
    if layout.footprint == RegionalAtlas.bounds {
      let observer = scene.controlledPose.position
      let nearDev = simd_distance_squared(observer, dev.position) < 65 * 65
      let baseDevClock = (daylightSeconds - devClockDelay + 720).truncatingRemainder(dividingBy: 720)
      let devClock = householdLife.effectiveDevClock(baseDevClock)
      if let routine = HouseholdLife.cityResidents.first(where: { $0.routine.person.usesTeaPerformance })?.routine {
        if !devDepartureHeld && householdLife.devAtWork
          && routine.pose(daylightSeconds: devClock).activity != .atWork
          && simd_distance(dev.position, TeaResident.home) > 0.01 && nearDev {
          devDepartureHeld = true
        }
        if devDepartureHeld {
          if !nearDev {
            // Offscreen, the desk is the safe shared handoff for both representations.
            dev = TeaResident()
            devDepartureHeld = false
          } else if simd_distance(dev.position, TeaResident.home) <= 0.01 {
            devDepartureHeld = false
          }
          if devDepartureHeld { devClockDelay = (devClockDelay + dt).truncatingRemainder(dividingBy: 720) }
        }
      }
      let adjusted = (daylightSeconds - devClockDelay + 720).truncatingRemainder(dividingBy: 720)
      let householdActors = householdLife.local
      let otherResidents = regionalLife.local
      let pedestrians = walkers
      let carPose = scene.car
      let traffic = avenue.isRegional ? avenue.cars : []
      let walkLayout = layout
      householdLife.update(daylightSeconds: daylightSeconds, observer: observer, devDaylightSeconds: adjusted,
        liveRain: weather.seed == nil ? nil : weather.rain,
        player: !scene.driving && transfer == nil ? scene.player.position : nil, step: dt, traffic:traffic) { from, to, id in
          // The whole sidestep must fit outdoors and be clear of static and
          // moving blockers. A rejected shoulder preserves the normal wait.
          guard InhabitedRooms.at(to) == nil,
                !traffic.contains(where: { $0.covers(to,radius:0.34) || $0.covers((from+to)*0.5,radius:0.34) }),
                RegionalAtlas.passable(to, radius:0.29),
                RegionalAtlas.passable((from+to)*0.5, radius:0.29),
                !KesarOutcrop.blocksWalk(from:from,to:to,radius:0.29),
                !walkLayout.pedestrianObstacles.contains(where: { $0.contains(to,margin:0.29) }),
                FollowCamera.clearDistance(from:from,toward:to,blockers:walkLayout.pedestrianObstacles,
                                           padding:0.29) >= simd_distance(from,to)-0.0001 else { return false }
          let segment = to-from
          let lengthSquared = simd_length_squared(segment)
          func clear(_ point: SIMD2<Float>, _ radius: Float) -> Bool {
            let t = lengthSquared > 0 ? max(0,min(1,simd_dot(point-from,segment)/lengthSquared)) : 0
            return simd_distance_squared(point,from+segment*t) >= radius*radius
          }
          guard householdActors.allSatisfy({ $0.routine.person.id == id || clear($0.pose.point,0.62) }),
                otherResidents.allSatisfy({ clear($0.pose.position,0.62) }),
                pedestrians.allSatisfy({ clear($0.position,0.64) }) else { return false }
          let forward = carPose.forward
          let side = SIMD2<Float>(-forward.y,forward.x)
          func vehicleSpace(_ point: SIMD2<Float>) -> SIMD2<Float> {
            let relative = point-carPose.position
            return [simd_dot(relative,side),simd_dot(relative,forward)]
          }
          let a = vehicleSpace(from), b = vehicleSpace(to)
          let carBounds = Bounds([-0.86,-2.17],[0.86,2.17])
          return !carBounds.contains(b,margin:0.29)
            && FollowCamera.clearDistance(from:a,toward:b,blockers:[carBounds],padding:0.29)
              >= simd_distance(a,b)-0.0001
        }
    }
    if KavyaBungalow.isLayout(layout) {
      switch visitTea.advance(dt) {
      case .none: break
      case .ready: message("Kettle ready · collect the tea")
      case .releaseGuest(let index): bungalowNeighbors.releaseTeaGuest(index)
      case .expired(let index): bungalowNeighbors.releaseTeaGuest(index); message("Tea visit ended · guest left")
      }
      bungalowPortraitTimer = max(0, bungalowPortraitTimer - dt)
      advanceBungalowSolo(dt)
      advanceBungalowCouple(dt)
      advanceBungalowIntimate(dt)
      bungalowNeighbors.advance(dt,player:scene.player.position,blockers:layout.pedestrianObstacles + bungalowDoors.blockers,rain:weather.rain)
      if bungalowNeighbors.needsLivingDoorOpen && bungalowDoors.nextActionOpens(.living) {
        bungalowDoors.toggle(.living)
      }
      if bungalowIntimate.scene == nil, eventTime <= 0, bungalowNeighbors.hasConversationToStart,
         let index = focusedBungalowNeighbor {
        let person = bungalowNeighbors.people[index]
        var candidate = bungalowCouple
        let extra = person.visit == .visiting && person.openingPending ? candidate.visitCallback(for: person.id) : nil
        if let line = bungalowNeighbors.initiateConversation(index, player: scene.player.position, extra: extra) {
          if let extra, line == person.name + ": " + extra { bungalowCouple = candidate }
          message(line, spoken: true)
          eventTime = 7
        }
      }
    } else { advanceNeighbors(dt) }
    let jumpPressed = input.jump
    let stretchPressed = input.stretch
    let stationaryRequest = input.stationaryRequest
    input.jump = false
    input.stretch = false
    input.stationaryRequest = nil
    blindPosition += min(dt*1.55,max(-dt*1.55,(blindDown ? 1 : 0) - blindPosition))
    daylightSeconds = (daylightSeconds + dt).truncatingRemainder(dividingBy: 720)
    weather.advance(dt)
    if regionalMovement {
      let point=scene.controlledPose.position
      let enclosed = !scene.driving && (InhabitedRooms.at(point) != nil ||
        layout.interiors[DistrictLayout.bootstrapRoomIndex]?.bounds.contains(point,margin:-0.08) == true)
      regionalExposure.update(enclosed:enclosed,cloud:weather.cover,dusk:dusk,dt:dt)
    }
    if photoCastEnabled || (TeaStudy.enabled && !KavyaBungalow.isLayout(layout)) {
      let p = scene.controlledPose.position
      kavyaClimate.advance(weather: weather, covered: scene.driving || PhotoCastPreview.sheltered(p, layout: layout),
                           dt: dt, velocity: scene.driving || transfer != nil ? .zero : lastWalkVelocity)
      if let idris = regionalLife.local.first(where: { $0.index == 0 }) {
        idrisClimate.advance(weather: weather, covered: PhotoCastPreview.sheltered(idris.pose.position, layout: layout),
                             dt: dt, velocity: idris.pose.velocity)
      }
    }
    time += dt
    if layout.footprint == RegionalAtlas.bounds {
      regionalLife.market.step(dt, scene:scene)
      let line=regionalLife.tick(dt,time:time,observer:scene.controlledPose.position,
        onFoot:!scene.driving && transfer==nil,blockers:layout.pedestrianObstacles,
        weather:weather.consequences,live:weather.seed != nil)
      if let line { message(line,spoken:true) }
      advanceChaiExchange(dt,jumped:jumpPressed)
      updateRegionalMotion(dt)
    }
    landingRecovery = max(0, landingRecovery - dt)
    eventTime = max(0, eventTime - dt)
    if var active = transfer {
      advanceHarbour(dt, jumped:true)
      phoneProgress = 0
      phoneFraming = 0
      let previous = active.progress
      active.progress = min(1, active.progress + dt / (active.entry?.duration ?? 0.82))
      if let entry = active.entry {
        yaw += entry.cameraTurn * (entry.frame(active.progress).chase - entry.frame(previous).chase)
      } else {
        // Release the driver's glance as the door opens. The pose and its
        // pivots leave the seat together during the existing exit animation.
        upperBody.advance(dt, acceleration: .zero, facing: facing, turnRate: 0, stride: 0,
                          viewYaw: yaw, viewPitch: pitch, reaching: true)
      }
      transfer = active.progress < 1 ? active : nil
      input.interact = false
      return
    }
    if advanceTeaServingMark(dt,jumped:jumpPressed) { return }
    if advanceHomeRoutine(dt, jumpPressed: jumpPressed) { return }
    if KavyaBungalow.isLayout(layout), !scene.driving, transfer == nil {
      if let request = stationaryRequest, jumpHeight == 0, homeBasinApproach == nil,
         homeRoutine == nil, wardrobeDressing == nil, visitShot == nil,
         !bungalowPickup.held, !bungalowPickup.changing, visitTea.stage == .idle,
         crouch < 0.05, squat < 0.05, !input.crouch, !input.squat,
         input.axes == .zero, input.turn == 0, simd_length_squared(lastWalkVelocity) < 0.01 {
        let forward = SIMD2<Float>(sin(facing),-cos(facing))
        let distance: Float = request == .bendBackward ? 0.45 : 0.75
        let direction = request == .bendBackward ? -forward : forward
        let point = scene.player.position
        let clear = FollowCamera.clearDistance(from:point,toward:point + direction * distance,
          blockers:layout.pedestrianObstacles + bungalowDoors.blockers,padding:0.12) >= distance - 0.01
        if stationaryPose.active == request || clear { stationaryPose.toggle(request) }
        else { message("Move clear to change pose") }
      }
      if !stationaryPose.isNeutral {
        if input.axes != .zero || input.turn != 0 || input.crouch || input.squat || jumpPressed || input.interact {
          stationaryPose.returnToStanding()
          input.interact = false
        }
        stationaryPose.advance(dt)
        if !stationaryPose.isNeutral {
          lastWalkVelocity = .zero
          homePerformance.sampleStationary(stationaryPose)
          return
        }
      }
    }
    if input.interact {
      input.interact = false
      input.cancelPhone()
      phoneProgress = 0
      interact()
      if transfer != nil {
        advanceHarbour(dt, jumped:true)
        phoneFraming = 0
        return
      }
    }
    if homeBasinApproach != nil && (input.axes != .zero || input.turn != 0 || input.crouch
      || input.squat || jumpPressed || jumpHeight > 0) {
      homeBasinApproach = nil
    }
    if stretchPressed && KavyaBungalow.isLayout(layout) && !scene.driving
      && transfer == nil && homeBasinApproach == nil && homeRoutine == nil
      && jumpHeight == 0 && landingRecovery == 0 && crouch < 0.05 && squat < 0.05
      && input.axes == .zero && input.turn == 0 && simd_length_squared(lastWalkVelocity) < 0.0025
      && !input.crouch && !input.squat {
      homePerformance.beginStretch()
    }
    advanceGreetingGesture(dt, jumped:jumpPressed)
    advancePhone(dt, jumped:jumpPressed)
    yaw += input.turn * dt * 2
    if input.turn != 0 { input.gazeFollowsTravel = false }
    updateTea(dt)
    advanceHarbour(dt, jumped: jumpPressed)
    if scene.driving {
      drive(dt)
      return
    }
    if jumpPressed && jumpHeight == 0 && crouch < 0.05 && squat < 0.05 && !input.crouch
      && !input.squat
      && !Self.shelf.contains(scene.player.position, margin: 0.28)
    {
      // Shift + Space makes a higher jump; normal Space is a small hop.
      highHomeJump = KavyaBungalow.isLayout(layout) && input.shift
      activeJumpSpeed = KavyaBungalow.isLayout(layout) ? (highHomeJump ? 3.4 : 3.0) : Self.jumpSpeed
      verticalSpeed = activeJumpSpeed
      landingRecovery = 0
    }
    if jumpHeight > 0 || verticalSpeed > 0 {
      verticalSpeed -= 9.81 * dt
      jumpHeight = max(0, jumpHeight + verticalSpeed * dt)
      if KavyaBungalow.isLayout(layout) && jumpHeight > Self.homeJumpClearance {
        jumpHeight = Self.homeJumpClearance
        verticalSpeed = min(0, verticalSpeed)
      }
      if jumpHeight == 0 {
        verticalSpeed = 0
        landingRecovery = Self.landingDuration
      }
    }
    let squatting = input.squat && jumpHeight == 0
    squat += max(-dt * 4, min(dt * 3.4, (squatting ? 1 : 0) - squat))
    let axes = squatting ? SIMD2<Float>.zero : input.axes
    let wantsLow =
      squatting || input.crouch || Self.shelf.contains(scene.player.position, margin: 0.28)
    let target: Float = wantsLow ? 1 : 0
    crouch += min(dt * 5, max(-dt * 5, target - crouch))
    let atHome = KavyaBungalow.isLayout(layout)
    let homeWalkSpeed: Float = atHome ? 1.15 : (regionalMovement ? RegionalLocomotion.walkSpeed : Self.walkSpeed)
    let speed: Float = crouch > 0.05 ? (atHome ? 0.78 : (regionalMovement ? 0.85 : 1.30))
      : (input.shift ? (atHome ? Self.homeSprintSpeed : (regionalMovement ? RegionalLocomotion.sprintSpeed : Self.sprintSpeed))
         : (input.option ? (regionalMovement ? RegionalLocomotion.runSpeed : Self.runSpeed) : (atHome && input.jog ? 2.30 : homeWalkSpeed)))
    let forward = Pose(position: .zero, heading: yaw).forward
    let wish = (forward * axes.y + SIMD2(-forward.y, forward.x) * axes.x)
      / max(1, simd_length(axes))
    let requested = wish * speed
    let motion: SIMD2<Float>
    aligningToTap = canServeTea && input.serveTea && teaFill < 1
    if bungalowPickup.approaching {
      let delta = BungalowPickup.stance - scene.player.position
      motion = delta / max(dt, simd_length(delta) / 0.65)
    } else if var approach = homeBasinApproach {
      let position = scene.player.position
      if abs(position.y - HomeBasinApproach.stance.y) < 0.01 { approach.crossing = true }
      homeBasinApproach = approach
      let destination = approach.crossing ? HomeBasinApproach.stance :
        SIMD2<Float>(position.x, HomeBasinApproach.stance.y)
      let delta = destination - position
      motion = delta / max(dt, simd_length(delta) / 0.9)
    } else if aligningToTap {
      let delta = Self.servingStance - scene.player.position
      // The interaction must stop exactly at the handle alignment point.
      motion = delta / max(dt, simd_length(delta) / 0.84)
    } else if squatting {
      motion = .zero
    } else {
      let bodyForward = Pose(position: .zero, heading: facing).forward
      let alignment = simd_dot(wish, bodyForward)
      let pushingOff = simd_dot(requested, lastWalkVelocity) > 0
      let pushOffScale = pushingOff && alignment < 0 ? max(0.15, 1 + alignment) : 1
      let target = requested * pushOffScale
      let change = target - lastWalkVelocity
      // Braking limits how quickly a moving body can reverse direction.
      let braking = simd_dot(change, lastWalkVelocity) < 0
      let rate: Float = regionalMovement ? (braking ? 12 : 7.5) : (braking ? 32 : 15)
      motion = PlanarVelocity.advance(
        current: lastWalkVelocity, target: target, acceleration: rate, duration: dt
      ) ?? lastWalkVelocity
    }
    let start = scene.player.position
    var p = start
    var wasBlocked = false
    let height = 1.66 - 0.295 * crouch + jumpHeight
    for axis in 0..<2 {
      var next = p
      next[axis] += motion[axis] * dt
      if clearWalk(next, height: height) { p = next }
      else if next[axis] != p[axis] { wasBlocked = true }
    }
    if let physicsWorld {
      do {
        let requested = p - start
        let result = try physicsWorld.movement(requested, velocity: motion)
        if simd_distance_squared(result.displacement, requested) > 1e-10 {
          wasBlocked = true
          let candidate = start + result.displacement
          if QuarterPhysicsWorld.correctionIsClear(from: start, to: candidate,
                 clear: { clearWalk($0, height: height, clearance: 0.006) }) {
            p = candidate
            try physicsWorld.push(result.impulse)
          } else {
            p = start
          }
        } else {
          try physicsWorld.push(result.impulse)
        }
      } catch {
        physicsFailure = "Experimental physics collision query failed: \(error)"
        event = physicsFailure!
        eventTime = 1.6
        self.physicsWorld = nil
        p = start
        wasBlocked = true
      }
    }
    let d = p - start
    let previousVelocity = lastWalkVelocity
    lastWalkVelocity = d / dt
    let travelDistance = simd_length(d)
    let velocity = travelDistance / dt
    // Cycle distances in the authored stance curves. Advance by actual movement after collision.
    let runWeight = (velocity - Self.walkSpeed) / (Self.runSpeed - Self.walkSpeed)
    let sprintWeight = (velocity - Self.runSpeed) / (Self.sprintSpeed - Self.runSpeed)
    let targetGait = regionalMovement ? RegionalLocomotion.gait(for: velocity) :
      max(0, min(1, runWeight)) + max(0, min(1, sprintWeight))
    if regionalMovement {
      regionalGaitResponse.advance(toward: [targetGait, min(1, velocity / 0.92), 0],
                                    angularFrequency: 26, seconds: dt)
      gaitBlend = min(2, max(0, regionalGaitResponse.value.x))
      if abs(gaitBlend - targetGait) < 0.0005 { gaitBlend = targetGait }
      stride = min(1, max(0, regionalGaitResponse.value.y))
      if stride < 0.005 { stride = 0 }
    } else {
      gaitBlend += min(dt * 8, max(-dt * 8, targetGait - gaitBlend))
      stride += (min(1, velocity / 1.2) - stride) * min(1, dt * 13)
    }
    let sizes: SIMD3<Float> = photoCastEnabled
      ? [1.22*0.86,2.06*0.76,2.60*0.72] : [1.22,2.06,2.60]
    let uprightCycleDistance = gaitBlend <= 1
      ? sizes.x + (sizes.y-sizes.x)*gaitBlend
      : sizes.y + (sizes.z-sizes.y)*(gaitBlend-1)
    let fallbackDistance: Float = crouch > 0.1 ? (photoCastEnabled ? 1.10*0.86 : 1.10) : uprightCycleDistance
    let strideLength = (regionalMovement ? RegionalSkinnedCast.cycleDistance("kavya",gait:gaitBlend,crouch:crouch) : nil)
      ?? fallbackDistance
    if !regionalMovement {
      gait = (gait + travelDistance * 2 * .pi / strideLength).remainder(dividingBy: 2 * .pi)
    }
    let previousFacing = facing
    if velocity > 0.01 {
      // Start rotating during deceleration when the player asks for a reversal.
      // If collision constrained the movement, keep facing the actual path.
      let reversing = simd_dot(d, requested) < 0
      let direction = reversing && !wasBlocked ? requested : d
      let wanted = atan2(direction.x, -direction.y)
      let diff = atan2(sin(wanted - facing), cos(wanted - facing))
      let turnRate: Float = regionalMovement ? (velocity > 1.0 ? 5.8 : 7.2) : 8
      facing += min(turnRate * dt, max(-turnRate * dt, diff))
    } else if let point = harbourRun.handling?.bollard ?? (chaiExchange?.interrupted == nil ? chaiExchange?.customer : nil) {
      let direction = point-p
      let angle = atan2(direction.x,-direction.y)-facing
      facing += simd_clamp(atan2(sin(angle),cos(angle)),-dt*6,dt*6)
    }
    if regionalMovement {
      let turn = atan2(sin(facing - previousFacing), cos(facing - previousFacing))
      let targetTurn = min(1,abs(turn)/max(0.001,dt)/5) * max(0,1-velocity/1.25)
      regionalTurnWeight += (targetTurn-regionalTurnWeight)*min(1,dt*14)
      let step = RegionalLocomotion.phaseAdvance(distance: travelDistance, turnRadians: turn,
        cycleDistance: strideLength, weight: stride, seconds: dt)
      gait = (gait + step * 2 * .pi).remainder(dividingBy: 2 * .pi)
    }
    scene.player = Pose(position: p, heading: facing)
    if bungalowPickup.approaching {
      if wasBlocked {
        bungalowPickup.cancel()
        message("Book approach blocked · Move clear, then press N")
      } else if simd_distance(p, BungalowPickup.stance) < 0.001 {
        bungalowPickup.arrived()
        facing = -.pi / 2
        scene.player.heading = facing
        lastWalkVelocity = .zero
      }
    }
    if let approach = homeBasinApproach {
      if wasBlocked {
        homeBasinApproach = nil
        message("Basin approach blocked · Move clear, then press E")
      } else if approach.crossing && simd_distance(p, HomeBasinApproach.stance) < 0.01 {
        homeBasinApproach = nil
        // Face squarely toward the counter; the slight lateral offset aligns
        // the authored wash pose with the stream.
        let targetFacing: Float = .pi
        if BungalowActivities.candidate(player: p, yaw: targetFacing, doors: bungalowDoors) == .basin,
           bungalowActivities.action(for: .basin) != nil {
          facing = targetFacing
          scene.player.heading = facing
          lastWalkVelocity = .zero
          homePerformance.beginWashHands()
          bungalowActivities.use(.basin)
        }
      }
    }
    if KavyaBungalow.isLayout(layout) {
      homePerformance.advance(dt, velocity: lastWalkVelocity, facing: facing,
                              crouch: crouch, squat: squat, jumpPhase: legPosePhase,
                              highJump: highHomeJump, interrupted: input.axes != .zero || input.turn != 0 || input.crouch
                                || input.squat || jumpPressed || jumpHeight > 0)
    }
    // The held handset sits to Kavya's right and below her eyes. Match the
    // signed speaker-angle convention and let the existing neck and head
    // dampers carry the glance into and out of the phone pose.
    let phoneGlance = SIMD2<Float>(-0.52,0.32) * phonePoseWeight
    let speaker = speakerAngles()
    let glance = speaker ?? (phonePoseWeight > 0 ? phoneGlance : nil)
    // Anticipate the requested direction. When collision clips a step, look
    // along the traversable part, or straight ahead if the wall stopped it.
    var path = wish
    if wasBlocked && wish != .zero { path = travelDistance > 0 ? d / travelDistance : .zero }
    upperBody.advance(dt, acceleration: (lastWalkVelocity - previousVelocity) / dt,
                      facing: facing, turnRate: (facing - previousFacing) / dt, stride: stride,
                      viewYaw: yaw, viewPitch: pitch, reaching: aligningToTap || teaReach > 0,
                      speaker: glance, travelDirection: input.gazeFollowsTravel ? path : nil)
    if regionalMovement {
      let distance = greetingLook.map { simd_distance(scene.player.position, SIMD2($0.eyes.x,$0.eyes.z)) }
      // Follow the handle with the eyes while the head stays oriented to Idris.
      // Retain the existing glance cancellation and let portrait acting ease out.
      let handle: V3? = chaiExchange.flatMap { trade in
        guard speaker != nil, replyingResident == 0, trade.interrupted == nil,
              trade.weight(time - trade.started) > 0.04 else { return nil }
        return trade.grip
      }
      func handleAim(from position: SIMD2<Float>, heading: Float, height: Float)
        -> (angles: SIMD2<Float>, distance: Float)? {
        guard let handle else { return nil }
        let offset = SIMD2(handle.x,handle.z) - position
        let distance = simd_length(offset)
        let yaw = heading - atan2(offset.x,-offset.y)
        guard cos(yaw) > 0, distance > 0.01 else { return nil }
        let down = Self.floor(at: position) + height - handle.y
        return ([atan2(sin(yaw),cos(yaw)),atan2(down,distance)],hypot(distance,down))
      }
      let playerAim = handleAim(from: scene.player.position, heading: facing, height: QuarterAdult.kavya.eyeHeight)
      let targetAngles = playerAim?.angles ?? speaker.map { SIMD2(1.23 * $0.x,$0.y) }
      let residual = targetAngles.map { target -> SIMD2<Float> in
        let yaw = upperBody.ribYaw + 0.55 * upperBody.angles.z + upperBody.headAngles.x
        let pitch = upperBody.angles.y + 0.45 * upperBody.angles.w + upperBody.headAngles.y
        return [target.x - yaw, target.y - pitch]
      }
      greetingEyes.advance(residual, distance: playerAim?.distance ?? distance ?? 1, actorID: 1)
      if let i = replyingResident {
        var reply: SIMD2<Float>?
        var replyDistance = distance
        if let speaker, let actor = regionalLife.local.first(where: { $0.index == i }) {
          let offset = scene.player.position - actor.pose.position
          let heading = actor.surveyOverride ? actor.pose.heading : actorMotion("resident.\(i)")?.heading ?? actor.pose.heading
          let delta = heading - atan2(offset.x,-offset.y)
          if let aim = handleAim(from: actor.pose.position, heading: heading, height: RegionalResident.roster[i].eyeHeight) {
            reply = aim.angles
            replyDistance = aim.distance
          } else if cos(delta) > 0 {
            reply = [atan2(sin(delta),cos(delta)), -speaker.y]
          }
        }
        replyEyes.advance(reply, distance: replyDistance ?? 1, actorID: UInt64(i + 2))
        if speaker == nil && replyEyes.fixation == nil { replyingResident = nil }
      }
    }
    if jumpHeight == 0 && landingRecovery == 0 && squat == 0 && !aligningToTap && teaReach == 0 {
      let sample = QuarterGaitSample(self)
      leftPlant = QuarterFootPlant.advance(leftPlant, root: scene.player, gait: sample, leg: 0)
      rightPlant = QuarterFootPlant.advance(rightPlant, root: scene.player, gait: sample, leg: 1)
    } else {
      leftPlant = nil
      rightPlant = nil
    }
  }
  private static let vehicleDynamics = PlanarVehicleMotion.Configuration(
    forwardSpeedLimit: 17, reverseSpeedLimit: 4.2,
    forwardAcceleration: 4.8, reverseAcceleration: 3.1,
    brakingAcceleration: 9, rollingResistance: 1.6,
    linearDrag: 0.24, quadraticDrag: 0.009, directionChangeDelay: 0.22, poweredTaper: 0.54
  )!

  /// All-road deterministic grip adaptation. The engine owns the wetness
  /// consequence; dry/reference lanes retain the proven handling configuration.
  static func regionalVehicleDynamics(grip:Float) -> PlanarVehicleMotion.Configuration {
    let traction = grip.isFinite ? min(1,max(0.55,grip)) : 1
    let dry=vehicleDynamics
    return PlanarVehicleMotion.Configuration(
      forwardSpeedLimit:dry.forwardSpeedLimit,reverseSpeedLimit:dry.reverseSpeedLimit,
      forwardAcceleration:dry.forwardAcceleration*traction,
      reverseAcceleration:dry.reverseAcceleration*traction,
      brakingAcceleration:dry.brakingAcceleration*traction,
      rollingResistance:dry.rollingResistance,linearDrag:dry.linearDrag,
      quadraticDrag:dry.quadraticDrag,directionChangeDelay:dry.directionChangeDelay,
      poweredTaper:dry.poweredTaper) ?? dry
  }

  private mutating func drive(_ dt: Float) {
    let axes = input.axes
    let current = scene.speed
    let brake = current * axes.y < 0
    brakeLights = brake || (axes.y < 0 && current == 0 && directionDelay > 0)
    let vehicleState = PlanarVehicleMotion.State(speed: current, directionDelay: directionDelay)!
    let grip = regionalMovement ? weather.consequences.tyreGripMultiplier : 1
    let motion = PlanarVehicleMotion.advance(
      vehicleState, throttle: axes.y, seconds: dt, configuration: Self.regionalVehicleDynamics(grip:grip)
    ) ?? vehicleState
    var speed = motion.speed
    directionDelay = motion.directionDelay
    // A rear-axle bicycle model makes the nose describe a wider arc in either direction.
    // At road speed the steering lock tapers to bound lateral acceleration.
    let lock: Float = min(Self.lowSpeedSteeringLock, atan(6.8 * grip * Self.axle / max(1, speed * speed)))
    let requested = axes.x * lock
    let steeringRate: Float = axes.x == 0 ? 2.5 : 1.85
    steerAngle += max(-steeringRate * dt, min(steeringRate * dt, requested - steerAngle))
    let old = scene.car
    let rear = old.position - old.forward * Self.axle / 2
    let travel = 0.5 * (current + speed) * dt
    let turn = travel * tan(steerAngle) / Self.axle
    let mid = Pose(position: .zero, heading: old.heading + turn / 2).forward
    var car = Pose(position: rear + mid * travel, heading: old.heading + turn)
    car.position += car.forward * Self.axle / 2
    let canMove = clearCar(car)
    if canMove {
      scene.car = car
      wheelAngle = (wheelAngle + travel / Self.tire).remainder(dividingBy: 2 * .pi)
      yaw += turn
    } else {
      speed = 0
    }
    let acceleration = max(-9, min(4.8, (speed - current) / dt))
    pitchLoad += (acceleration * 0.0029 - pitchLoad) * min(1, dt * 7)
    let lateral = speed * speed * tan(steerAngle) / Self.axle
    rollLoad += (max(-0.031, min(0.031, lateral * 0.004)) - rollLoad) * min(1, dt * 8)
    scene.speed = speed
    // With the chase camera straight ahead, look a short distance around
    // the bend. A deliberate side glance takes priority. Only a turn the
    // car actually completes contributes to anticipation.
    let heading = scene.car.heading
    let lead = canMove ? max(-0.42, min(0.42, 0.45 * turn / dt)) : 0
    let lookAhead = lead * max(0, cos(heading - yaw))
    upperBody.advance(dt, acceleration: .zero, facing: heading, turnRate: 0, stride: 0,
                      viewYaw: yaw + lookAhead, viewPitch: pitch, reaching: false)
    if !isDenseCoast && simd_distance(scene.car.position, layout.goal) < 3 { scene.goalReached = true }
  }
}
