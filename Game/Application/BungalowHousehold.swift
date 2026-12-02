import AegisCore
import simd

enum HomeAction: String, CaseIterable {
  case sitSofa, sitSofaRelaxed, sitBed, sleepBed, washDishes, eatFood
  case cookFood, useToilet, emergencyRelief, shower, swim, exit

  var title: String {
    switch self {
    case .sitSofa: "Sit on sofa"
    case .sitSofaRelaxed: "Relax in the sofa corner"
    case .sitBed: "Sit on bed"
    case .sleepBed: "Sleep on bed"
    case .washDishes: "Wash dishes"
    case .eatFood: "Eat prepared food"
    case .cookFood: "Cook food"
    case .useToilet: "Use toilet"
    case .emergencyRelief: "Relieve bladder"
    case .shower: "Take shower"
    case .swim: "Enter pool"
    case .exit: "Finish and stand up"
    }
  }

  var activityStatus: String {
    switch self {
    case .sitSofa: "Sitting on the sofa"
    case .sitSofaRelaxed: "Relaxing in the sofa corner"
    case .sitBed: "Sitting on the bed"
    case .sleepBed: "Resting in bed"
    case .washDishes: "Washing dishes"
    case .eatFood: "Eating"
    case .cookFood: "Cooking"
    case .useToilet: "Using the toilet"
    case .emergencyRelief: "Relieving bladder"
    case .shower: "Showering"
    case .swim: "Swimming"
    case .exit: "Finishing activity"
    }
  }

  var exitTitle: String {
    switch self {
    case .swim: "Leave the pool"
    case .sleepBed: "Get out of bed"
    case .sitSofa, .sitSofaRelaxed, .sitBed, .useToilet, .emergencyRelief: "Stand up"
    default: "Finish activity"
    }
  }

  var stance: SIMD2<Float> {
    switch self {
    case .sitSofa: [43.05,-5.10]
    case .sitSofaRelaxed: [43.05,-4.05]
    case .sitBed: [44.3,5.25]
    case .sleepBed: [46.0,5.25]
    case .washDishes: [53.7,-6.30]
    case .eatFood: [54.70,-3.40]
    case .cookFood: [54.51,-3.50]
    case .useToilet: [57.18,5.45]
    case .shower: [57.2,4.45]
    case .swim: [51.58,14.0]
    case .emergencyRelief, .exit: .zero
    }
  }

  var poseOffset: SIMD3<Float> {
    switch self {
    case .sitSofa: [-0.25,0,0]
    case .sitSofaRelaxed: [-0.25,0,0]
    case .sitBed: [0,0,0.42]
    case .sleepBed: [-1.7,0,1.65]
    case .useToilet: [0,0,0.60]
    case .shower: [0.9,0,0]
    default: .zero
    }
  }

  var heading: Float {
    switch self {
    case .sitSofa, .sitSofaRelaxed, .shower: .pi / 2
    case .sitBed, .sleepBed, .washDishes, .eatFood, .cookFood, .useToilet: 0
    case .swim: .pi / 2
    case .emergencyRelief, .exit: 0
    }
  }

  var transitionDuration: Float {
    switch self {
    case .sitSofa, .sitBed: 1.4
    case .sitSofaRelaxed, .sleepBed: 2
    case .swim: 1.5
    case .useToilet, .emergencyRelief: 2.4
    case .shower: 3.6
    default: 0.65
    }
  }

  var clip: BungalowCharacterPerformance.Clip? {
    switch self {
    case .sitSofa: .sitSofa
    case .sitSofaRelaxed: .sitSofaRelaxed
    case .sitBed: .sitBed
    case .sleepBed: .sleepBed
    case .washDishes: .washDishes
    case .eatFood: .eatFood
    case .cookFood: .cookFood
    case .useToilet: .useToilet
    case .emergencyRelief: .squat
    case .shower: .shower
    case .swim: .swim
    case .exit: nil
    }
  }
}

struct HomeActionOption {
  let id: HomeAction
  let title: String
  let enabled: Bool
}

struct PoolAccess {
  let entry: SIMD2<Float>
  let landing: SIMD2<Float>
  let heading: Float

  static func candidates(near point: SIMD2<Float>) -> [PoolAccess] {
    let x = min(57.6, max(53.4, point.x))
    let z = min(15.6, max(12.4, point.y))
    return [
      PoolAccess(entry:[51.58,z], landing:[53.4,z], heading:.pi/2),
      PoolAccess(entry:[59.42,z], landing:[57.6,z], heading:-.pi/2),
      PoolAccess(entry:[x,10.58], landing:[x,12.4], heading:.pi),
      PoolAccess(entry:[x,17.42], landing:[x,15.6], heading:0),
    ]
  }
}

struct HomeRoutine {
  enum Phase { case approach, enter, active, exit }
  enum Dressing { case lower, upper, all }
  let action: HomeAction
  let stance: SIMD2<Float>
  let poolLanding: SIMD2<Float>
  let heading: Float
  init(action: HomeAction, pool: PoolAccess? = nil, reliefPosition: SIMD2<Float>? = nil,
       reliefHeading: Float? = nil) {
    self.action = action
    stance = reliefPosition ?? pool?.entry ?? action.stance
    poolLanding = pool?.landing ?? Self.poolInside
    heading = reliefHeading ?? pool?.heading ?? action.heading
  }
  var phase: Phase = .approach
  var dressing: Dressing?
  var transitionDuration: Float {
    switch action {
    case .useToilet, .emergencyRelief, .shower:
      switch dressing {
      case .lower: 2.4
      case .upper: 1.4
      case .all: 3.6
      case nil: action == .useToilet ? 1.4 : action == .emergencyRelief ? 1.0 : 0.65
      }
    default: action.transitionDuration
    }
  }
  var elapsed: Float = 0
  var garmentDrop: SIMD2<Float>?
  var garmentExitProgress: Float = 0
  var reliefElapsed: Float = 0
  var reliefCompleted = false
  var ownsWater = false
  var swimmingExitReturn = false
  var exitOffset = SIMD3<Float>.zero
  var poolExitStart = SIMD2<Float>.zero
  var exitClipTime: Float = 0
  var exitDuration: Float = 0.65
  static let poolInside = SIMD2<Float>(53.40,14)
  static let poolBounds = Bounds([53.40,12.40],[57.60,15.60])
}
