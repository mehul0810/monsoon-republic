import AegisCore
import simd

/// One vertex buffer per city material. Cull triangle-aligned ranges in
/// their original order and coalesce neighbours before encoding. Every
/// pass (including light and mirror) supplies its own clip planes.
struct CityDrawPlan {
  enum Pass: Int, CaseIterable { case sun, contact, mirror, color }
  struct Report {
    var checked = 0
    var skipped = 0
    var avoidedVertices = 0
    var draws = 0
    var submittedVertices = 0

    mutating func add(_ r: Report) {
      checked += r.checked
      skipped += r.skipped
      avoidedVertices += r.avoidedVertices
      draws += r.draws
      submittedVertices += r.submittedVertices
    }
  }

  static let batch = 3072
  let count: Int
  private let groups: [StaticClipBounds?]

  init?(count: Int, active: Bool, bounds: (Range<Int>) -> StaticClipBounds?) {
    guard count > 0, count.isMultiple(of:3), count <= 4096*Self.batch else { return nil }
    self.count = count
    groups = active ? stride(from:0,to:count,by:Self.batch).map { first in
      bounds(first..<min(first+Self.batch,count))
    } : []
  }

  func encode(_ planes: StaticClipPlanes?, emit: (Int,Int) -> Void) -> Report {
    var result = Report()
    guard let planes, !groups.isEmpty else {
      emit(0,count)
      result.draws = 1
      result.submittedVertices = count
      return result
    }
    var start = 0
    result.checked = groups.count
    for (index,box) in groups.enumerated() {
      guard let box, planes.excludes(box) else { continue }
      let first = index*Self.batch
      if first > start {
        emit(start,first-start)
        result.draws += 1
      }
      start = min(count,first+Self.batch)
      result.skipped += 1
      result.avoidedVertices += start-first
    }
    if start < count {
      emit(start,count-start)
      result.draws += 1
    }
    result.submittedVertices = count-result.avoidedVertices
    return result
  }
}
