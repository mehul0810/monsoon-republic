/// Authored facial poses layered over the active body animation.
enum BungalowExpressionOverlay {
  static func target(for action: HomeAction) -> (clip: String, time: Float)? {
    switch action {
    // The bedtime clip already contains its own closing eyelids.
    case .sleepBed: nil
    case .washDishes, .cookFood, .useToilet, .emergencyRelief: ("faceGlance",0.75)
    case .sitSofa, .sitSofaRelaxed, .sitBed, .eatFood, .shower: ("faceSmile",1.5)
    case .swim: ("faceGlance",0.75)
    case .exit: nil
    }
  }
}
