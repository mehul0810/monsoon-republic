import simd

/// Playback state for the home avatar. The player controller owns movement,
/// collision and jump height; these clips provide only the visible pose.
struct BungalowCharacterPerformance {
  enum Clip: String {
    case idle, walk, jog, run, sprint, back, left, right
    case crouch, squat, jump, jumpHigh, stretch, bendForward, bendBackward, handsKnees, bookReach, pushDoor, pullDoor, reach, washHands
    case sitSofa, sitSofaRelaxed, sitBed, sleepBed, washDishes, eatFood
    case cookFood, useToilet, shower, swim, giveCup
  }

  private(set) var clip: Clip = .idle
  private(set) var time: Float = 0
  private var actionDuration: Float = 0
  private var actionElapsed: Float = 0
  private var actionClipDuration: Float = 0
  private var actionDoor: BungalowDoors.Room?
  private var household: Clip?
  private var gaitPhase: Float = 0
  private var gaitSource: Clip?
  private var gaitBlendElapsed: Float = 0
  private static let gaitBlendDuration: Float = 0.18
  private static let forwardGaits: [Clip] = [.walk,.jog,.run,.sprint]

  /// Previous clip stays phase-matched while it fades out on pace changes.
  var gaitBlend: (clip: Clip, time: Float, weight: Float)? {
    guard let gaitSource else { return nil }
    let fraction = min(1, max(0, gaitBlendElapsed / Self.gaitBlendDuration))
    let smooth = fraction * fraction * (3 - 2 * fraction)
    return (gaitSource, gaitPhase * Self.gaitDuration(gaitSource), 1 - smooth)
  }

  private static func gaitDuration(_ clip: Clip) -> Float {
    switch clip {
    case .walk: 1.25
    case .jog: 22.0 / 24
    case .run: 0.75
    case .sprint: 14.0 / 24
    default: 0
    }
  }

  private static let interactionClipDuration: Float = 1.2
  private static let jumpClipDuration: Float = 1.625

  mutating func beginDoor(_ room: BungalowDoors.Room, opening: Bool,
                          player: SIMD2<Float>, progress: Float) {
    let angle = progress * (.pi / 2) * room.swing
    let normal = SIMD2<Float>(cos(angle), -sin(angle))
    let playerSide = simd_dot(player - room.hinge, normal)
    let direction = room.swing * (opening ? 1 : -1)
    begin(playerSide * direction > 0 ? .pullDoor : .pushDoor,
          duration: BungalowDoors.duration, door: room)
  }

  mutating func sampleStationary(_ pose: BungalowStationaryPose) {
    guard let active = pose.active else { return }
    cancelAction()
    household = nil
    gaitSource = nil
    clip = active.clip
    time = pose.progress * BungalowStationaryPose.duration
  }

  mutating func beginStretch() {
    begin(.stretch, duration: 2, door: nil, clipDuration: 2)
  }

  mutating func beginReach() {
    begin(.reach, duration: Self.interactionClipDuration, door: nil)
  }

  mutating func beginGiveCup() {
    begin(.giveCup, duration: 1.6, door: nil, clipDuration: 1.6)
  }

  mutating func beginSip() {
    // The existing hand-to-mouth cycle includes a tracked right palm.
    begin(.eatFood, duration: 1.8, door: nil, clipDuration: 1.2)
  }

  mutating func beginWashHands() {
    begin(.washHands, duration: 3, door: nil, clipDuration: 2.8)
  }

  private mutating func begin(_ next: Clip, duration: Float, door: BungalowDoors.Room?,
                              clipDuration: Float = Self.interactionClipDuration) {
    gaitSource = nil
    clip = next
    time = 0
    actionElapsed = 0
    actionDuration = duration
    actionClipDuration = clipDuration
    actionDoor = door
  }

  mutating func doorBlocked(_ room: BungalowDoors.Room) {
    if actionDoor == room { cancelAction() }
  }

  mutating func beginHousehold(_ next: Clip) {
    cancelAction()
    household = next
    gaitSource = nil
    clip = next
    time = 0
  }

  mutating func endHousehold() { household = nil }

  mutating func sampleHousehold(at seconds: Float) {
    guard household != nil else { return }
    time = max(0, seconds)
  }

  mutating func interrupt() { cancelAction(); endHousehold() }

  private mutating func cancelAction() {
    actionDuration = 0
    actionElapsed = 0
    actionDoor = nil
  }

  mutating func advance(_ dt: Float, velocity: SIMD2<Float>, facing: Float,
                        crouch: Float, squat: Float, jumpPhase: Float,
                        highJump: Bool = false, interrupted: Bool) {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return }
    if interrupted { cancelAction() }
    if let household {
      if clip != household { clip = household; time = 0 }
      time += dt
      return
    }
    if actionDuration > 0 {
      actionElapsed = min(actionDuration, actionElapsed + dt)
      time = actionElapsed / actionDuration * actionClipDuration
      if actionElapsed < actionDuration { return }
      cancelAction()
    }
    let next: Clip
    let speed = simd_length(velocity)
    if jumpPhase != 0 {
      next = highJump ? .jumpHigh : .jump
    } else if squat > 0.05 {
      next = .squat
    } else if crouch > 0.05 {
      next = .crouch
    } else if speed < 0.05 {
      next = .idle
    } else {
      let forward = SIMD2<Float>(sin(facing), -cos(facing))
      let right = SIMD2<Float>(-forward.y, forward.x)
      let along = simd_dot(velocity, forward) / speed
      let across = simd_dot(velocity, right) / speed
      if along < -0.5 { next = .back }
      else if abs(across) > 0.7 { next = across < 0 ? .left : .right }
      else if speed < 1.9 { next = .walk }
      else if speed < 2.65 { next = .jog }
      else if speed < 4.2 { next = .run }
      else { next = .sprint }
    }
    var selected = next
    var beganBlend = false
    if let currentIndex = Self.forwardGaits.firstIndex(of:clip),
       let desiredIndex = Self.forwardGaits.firstIndex(of:next), currentIndex != desiredIndex {
      // Finish the current pair before moving to the next neighboring pace.
      // This avoids replacing a partially blended pose with a third clip.
      if gaitSource != nil { selected = clip }
      else {
        selected = Self.forwardGaits[currentIndex + (desiredIndex > currentIndex ? 1 : -1)]
        gaitSource = clip
        gaitBlendElapsed = 0
        beganBlend = true
      }
    } else if !Self.forwardGaits.contains(next) {
      gaitSource = nil
    }
    if clip != selected { clip = selected; time = 0 }
    if gaitSource != nil && !beganBlend {
      gaitBlendElapsed += dt
      if gaitBlendElapsed >= Self.gaitBlendDuration { gaitSource = nil }
    }
    let rendered = selected
    if rendered == .jump || rendered == .jumpHigh {
      let phase = jumpPhase < 0 ? 1 + jumpPhase * 0.18 : min(1, jumpPhase)
      time = max(0, phase) * Self.jumpClipDuration
    } else {
      let cycleDistance: Float
      let clipDuration: Float
      switch rendered {
      case .walk: (cycleDistance, clipDuration) = (1.22, 1.25)
      case .jog: (cycleDistance, clipDuration) = (1.65, 22.0 / 24)
      case .run: (cycleDistance, clipDuration) = (2.06, 0.75)
      // The authored sprint's planted-foot travel is shorter than the
      // procedural run; use its measured cycle distance for playback.
      case .sprint: (cycleDistance, clipDuration) = (1.80, 14.0 / 24)
      case .back: (cycleDistance, clipDuration) = (1.10, 1.50)
      case .left, .right: (cycleDistance, clipDuration) = (1.00, 40.0 / 24)
      default: (cycleDistance, clipDuration) = (0, 0)
      }
      if cycleDistance > 0 {
        gaitPhase = (gaitPhase + speed * dt / cycleDistance).truncatingRemainder(dividingBy: 1)
        time = gaitPhase * clipDuration
      } else {
        time += dt
      }
    }
  }
}
