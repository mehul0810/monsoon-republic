import simd

/// Playback state for the home avatar. The player controller owns movement,
/// collision and jump height; these clips provide only the visible pose.
struct BungalowCharacterPerformance {
  enum Clip: String {
    case idle, walk, jog, run, sprint, back, left, right
    case crouch, squat, jump, pushDoor, pullDoor, reach, washHands
    case sitSofa, sitSofaRelaxed, sitBed, sleepBed, washDishes, eatFood
    case cookFood, useToilet, shower, swim
  }

  private(set) var clip: Clip = .idle
  private(set) var time: Float = 0
  private var actionDuration: Float = 0
  private var actionElapsed: Float = 0
  private var actionClipDuration: Float = 0
  private var actionDoor: BungalowDoors.Room?
  private var household: Clip?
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

  mutating func beginReach() {
    begin(.reach, duration: Self.interactionClipDuration, door: nil)
  }

  mutating func beginWashHands() {
    begin(.washHands, duration: 3, door: nil, clipDuration: 2.8)
  }

  private mutating func begin(_ next: Clip, duration: Float, door: BungalowDoors.Room?,
                              clipDuration: Float = Self.interactionClipDuration) {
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
                        interrupted: Bool) {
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
    if jumpPhase > 0 {
      next = .jump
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
    if clip != next { clip = next; time = 0 }
    if next == .jump {
      time = min(1, max(0, jumpPhase)) * Self.jumpClipDuration
    } else {
      let nominalSpeed: Float
      switch next {
      case .walk, .back, .left, .right: nominalSpeed = 1.58
      case .jog: nominalSpeed = 2.2
      case .run: nominalSpeed = 3.35
      case .sprint: nominalSpeed = 5.2
      default: nominalSpeed = 0
      }
      let rate = nominalSpeed > 0 ? max(0.35, min(1.5, speed / nominalSpeed)) : 1
      time += dt * rate
    }
  }
}
