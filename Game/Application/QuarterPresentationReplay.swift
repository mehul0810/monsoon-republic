import AegisCore
import AegisPlatform
import MonsoonMissions

@MainActor
struct QuarterPresentationReplay {
  static let width = 3840
  static let height = 2160
  static let recordedLaps = 3

  struct Frame {
    let session: QuarterSession
    let objective: StreetRouteObjective
  }

  let frames: [Frame]
  var recordedSubmissions: Int { frames.count * Self.recordedLaps }
  var totalSubmissions: Int { frames.count + recordedSubmissions }

  init(layout: StreetLayout, visitDev: Bool = false) throws {
    var frames = [Frame]()
    let maximumSteps = NativePresentationCapture.maximumSubmissions / Self.recordedLaps
    try QuarterMotionQA.replay(layout: layout, route: visitDev ? .doorwayGreeting : .through, eachStep: { session, objective in
      guard frames.count < maximumSteps else { throw QuarterMotionQA.Failure.route }
      frames.append(Frame(session: session.presentationSnapshot(), objective: objective))
    }, sample: { _, _ in })
    guard !frames.isEmpty else { throw QuarterMotionQA.Failure.route }
    self.frames = frames
  }
}
