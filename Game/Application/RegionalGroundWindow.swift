import AegisCore
import MonsoonWorld

/// Ground vertex reservations only. A transition may hold both the old and staged
/// windows until all uploads succeed. Textures, rock data and GPU retirement are separate.
struct RegionalGroundWindow<Payload> {
  typealias Sector = RegionalAtlas.Sector
  private typealias Window = WorldSectorWindow<Sector, Payload>
  static var sectorBytes: Int { 8 << 20 }
  enum Fault: Error { case invalidOrigin }
  private let base: WorldPosition
  init(base: WorldPosition = WorldPosition(meters: .zero)!) { self.base = base }

  private var window = Window(maximumSectors: 25, maximumSectorBytes: sectorBytes,
                              maximumResidentBytes: 25 * sectorBytes)!
  var count: Int { window.residentCount }
  func payload(_ sector: Sector) -> Payload? { window.payload(for: sector) }

  func localCorner(_ sector: Sector, near eye: SIMD2<Double>, limit: Double) -> SIMD3<Float>? {
    guard let viewer = base.offset(by: [eye.x, 0, eye.y]) else { return nil }
    return window.localOrigin(for: sector, relativeTo: viewer, maximumAxisOffsetMeters: limit)
  }

  func loading(_ sectors: [Sector], upload: (Sector) throws -> Payload) throws -> Self {
    var next = self
    let requests = try sectors.map { sector in
      let p = sector.lower
      guard let origin = base.offset(by: [Double(p.x),0,Double(p.y)]),
            origin.relative(to: base, maximumAxisOffsetMeters: Double(Float.greatestFiniteMagnitude))
              == SIMD3<Float>(p.x,0,p.y) else { throw Fault.invalidOrigin }
      return Window.Request(id: sector, origin: origin,
                            residentBytes: Self.sectorBytes)
    }
    try next.window.reconcile(requests) { try upload($0.id) }
    return next
  }
}
