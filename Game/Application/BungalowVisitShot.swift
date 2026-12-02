import AegisCore
import MonsoonWorld
import simd

/// Short, skippable live views. The simulation and tea state keep advancing.
struct BungalowVisitShot {
  enum Kind: Equatable { case welcome(Int), serve(Int) }
  let kind: Kind
  let caption: String
  let duration: Float
  var elapsed: Float = 0
  var view: QuarterViewpoint? = nil

  var guest: Int {
    switch kind { case .welcome(let index), .serve(let index): index }
  }
}

extension QuarterSession {
  mutating func beginVisitShot(_ kind: BungalowVisitShot.Kind) {
    guard KavyaBungalow.isLayout(layout) else { return }
    let index: Int
    switch kind { case .welcome(let i), .serve(let i): index = i }
    guard bungalowNeighbors.people.indices.contains(index),
          bungalowNeighbors.people[index].visit == .visiting else { return }
    let name = bungalowNeighbors.people[index].name
    let prompt: String
    switch kind {
    case .welcome: prompt = "Kavya: Would you like some tea?"
    case .serve: prompt = "Kavya: Here you are."
    }
    // Use the reply posted by the accepted interaction, including mint choice.
    let reply = event.hasPrefix(name + ":") ? "\n" + event : ""
    visitShot = BungalowVisitShot(kind:kind,caption:prompt + reply,duration:3.2)
    let view = makeVisitShotViewpoint()
    visitShot?.view = view
  }

  mutating func skipVisitShot() {
    if case .serve = visitShot?.kind { finishTeaHandoffPresentation() }
    visitShot = nil
  }

  mutating func advanceVisitShot(_ dt: Float) {
    guard var shot = visitShot, dt.isFinite, dt > 0, dt <= 0.1 else { return }
    shot.elapsed = min(shot.duration,shot.elapsed + dt)
    visitShot = shot.elapsed >= shot.duration ? nil : shot
  }

  /// Find a view of both actual actors, rejecting wall and furniture occlusion.
  /// If no candidate is clear, the regular player camera remains authoritative.
  func visitShotViewpoint() -> QuarterViewpoint? { visitShot?.view }

  private func makeVisitShotViewpoint() -> QuarterViewpoint? {
    guard let shot = visitShot, bungalowNeighbors.people.indices.contains(shot.guest) else { return nil }
    let player = scene.player.position
    let guest = bungalowNeighbors.people[shot.guest].position
    let middle = (player + guest) * 0.5
    let axis = guest - player
    let length = simd_length(axis)
    guard length > 0.05, length < 3 else { return nil }
    let side = SIMD2<Float>(-axis.y,axis.x) / length
    let forward = axis / length
    let blockers = layout.pedestrianObstacles + bungalowDoors.blockers
    let directions = [side, -side, simd_normalize(side + forward * 0.5),
                      simd_normalize(-side + forward * 0.5),
                      simd_normalize(side - forward * 0.5), simd_normalize(-side - forward * 0.5),
                      simd_normalize(side * 0.35 + forward), simd_normalize(-side * 0.35 + forward),
                      simd_normalize(side * 0.35 - forward), simd_normalize(-side * 0.35 - forward)]
    let distances: [Float]
    switch shot.kind {
    case .welcome: distances = [1.15,1.35,1.65,2.3,2.8]
    case .serve: distances = [1.05,1.25,1.55,2.3,2.8]
    }
    for radius in distances {
      for direction in directions {
        let eye2 = middle + direction * radius
        guard layout.footprint.contains(eye2,margin:-0.12),
              !blockers.contains(where:{ $0.contains(eye2,margin:0.12) }) else { continue }
        let clear = [player,guest].allSatisfy { actor in
          let distance = simd_distance(actor,eye2)
          return distance > 0.65 && FollowCamera.clearDistance(from:actor,toward:eye2,
            blockers:blockers,padding:0.06) >= distance - 0.01
        }
        guard clear else { continue }
        let floor = (QuarterSession.floor(at:player,layout:layout) + QuarterSession.floor(at:guest,layout:layout)) * 0.5
        return QuarterViewpoint(eye:[eye2.x,floor+1.42,eye2.y],target:[middle.x,floor+1.24,middle.y])
      }
    }
    return nil
  }
}
