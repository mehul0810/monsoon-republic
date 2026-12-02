import AegisCore
import Foundation
import MonsoonWorld
import simd

enum BungalowPhotography {
  enum Subject: Equatable { case garden, portrait(Int) }

  static let width = 320
  static let height = 180
  static let bytes = width * height * 4
  static let frameCentre: V3 = [44.94, 0.635, -5.23]

  static func view(for subject: Subject, in session: QuarterSession) -> QuarterViewpoint? {
    let player = session.scene.player.position
    let floor = QuarterSession.floor(at: player)
    switch subject {
    case .garden:
      let eye: V3 = [player.x, floor + 1.66, player.y]
      let pitch = max(-0.4, min(0.35, session.pitch))
      return QuarterViewpoint(eye: eye, target: eye + [sin(session.yaw), -pitch, -cos(session.yaw)])
    case .portrait(let index):
      guard session.bungalowNeighbors.people.indices.contains(index) else { return nil }
      let guest = session.bungalowNeighbors.people[index].position
      let offset = guest - player
      let distance = simd_length(offset)
      guard distance > 0.3, distance < 1.85 else { return nil }
      let middle = (guest + player) * 0.5
      let side = SIMD2<Float>(-offset.y, offset.x) / distance
      let blockers = session.layout.pedestrianObstacles + session.bungalowDoors.blockers
      for radius: Float in [1.65, 1.35, 1.05, 0.83] {
        for direction in [side, -side] {
          let candidate = middle + direction * radius
          guard session.layout.footprint.contains(candidate),
                !blockers.contains(where: { $0.contains(candidate, margin: 0.12) }),
                [player, guest].allSatisfy({ actor in
                  FollowCamera.clearDistance(from: actor, toward: candidate, blockers: blockers, padding: 0.04)
                    >= simd_distance(actor, candidate) - 0.01
                }) else { continue }
          let look = atan2(candidate.x - player.x, player.y - candidate.y)
          return QuarterViewpoint(eye: [candidate.x, floor + 1.53, candidate.y],
                                  target: [middle.x, floor + 1.25, middle.y], playerFacing: look)
        }
      }
      return nil
    }
  }

  static func load(from url: URL) throws -> Data? {
    try readExactDistrictBytes(from: url, expected: bytes)
  }

  static func save(_ data: Data, to url: URL) throws {
    guard data.count == bytes else { throw CocoaError(.fileWriteUnknown) }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    try data.write(to: url, options: .atomic)
  }
}
