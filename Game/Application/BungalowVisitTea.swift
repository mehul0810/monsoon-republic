import simd

/// Bungalow-only, replayable tea preparation. A guest is held only while a
/// request is active, with a bounded timeout so other visits can proceed.
struct BungalowVisitTea {
  enum Stage: Equatable { case idle, offered, filled, brewing, ready, carrying, served, drunk }
  enum Update { case none, ready, releaseGuest(Int), expired(Int) }
  static let mintPosition = SIMD2<Float>(48,-12)
  static let brewDuration: Float = 7
  static let fillDuration: Float = 1.2
  static let guestTimeout: Float = 120
  static let servedPause: Float = 6

  private(set) var stage: Stage = .idle
  private(set) var mintCollected = false
  private(set) var guestID: Int?
  private(set) var brewingSeconds: Float = 0
  private(set) var fillSeconds: Float = 0
  private(set) var guestWait: Float = 0
  private(set) var servedSeconds: Float = 0

  mutating func collectMint() {
    guard stage == .idle || stage == .offered else { return }
    mintCollected = true
  }

  mutating func offer(to guest: Int) {
    guard stage == .idle else { return }
    guestID = guest
    stage = .offered
  }

  mutating func fill() {
    guard stage == .idle || stage == .offered else { return }
    stage = .filled
    fillSeconds = Self.fillDuration
  }

  mutating func brew() {
    guard stage == .filled else { return }
    stage = .brewing
    brewingSeconds = Self.brewDuration
  }

  mutating func collect() {
    guard stage == .ready else { return }
    stage = .carrying
  }

  mutating func serve() {
    guard stage == .carrying, guestID != nil else { return }
    stage = .served
    servedSeconds = 0
  }

  mutating func drink() {
    guard stage == .carrying, guestID == nil else { return }
    stage = .drunk
  }

  mutating func reset() { self = BungalowVisitTea() }

  mutating func advance(_ dt: Float) -> Update {
    guard dt.isFinite, dt > 0, dt <= 0.1 else { return .none }
    fillSeconds = max(0,fillSeconds - dt)
    if let guestID, stage != .served && stage != .drunk {
      guestWait += dt
      if guestWait >= Self.guestTimeout {
        reset()
        return .expired(guestID)
      }
    }
    if stage == .served, let guestID, servedSeconds < Self.servedPause {
      servedSeconds = min(Self.servedPause, servedSeconds + dt)
      if servedSeconds >= Self.servedPause { return .releaseGuest(guestID) }
    }
    if stage == .brewing {
      brewingSeconds = max(0, brewingSeconds - dt)
      if brewingSeconds == 0 {
        stage = .ready
        return .ready
      }
    }
    return .none
  }
}
