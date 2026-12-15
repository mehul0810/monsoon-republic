import AegisCore
import MonsoonWorld

/// Ground vertex reservations only. A transition may hold both the old and staged
/// windows until all uploads succeed. Textures, rock data and GPU retirement are separate.
struct RegionalGroundWindow<Payload> {
  typealias Sector = RegionalAtlas.Sector
  private typealias Window = WorldSectorWindow<Sector, Payload>
  static var sectorBytes: Int { 8 << 20 }
  private var window = Window(maximumSectors: 25, maximumSectorBytes: sectorBytes,
                              maximumResidentBytes: 25 * sectorBytes)!
  var count: Int { window.residentCount }
  func payload(_ sector: Sector) -> Payload? { window.payload(for: sector) }

  func loading(_ sectors: [Sector], upload: (Sector) throws -> Payload) throws -> Self {
    var next = self
    let requests = sectors.map { sector in
      let p = sector.lower
      return Window.Request(id: sector, origin: WorldPosition(meters: [Double(p.x),0,Double(p.y)])!,
                            residentBytes: Self.sectorBytes)
    }
    try next.window.reconcile(requests) { try upload($0.id) }
    return next
  }
}
