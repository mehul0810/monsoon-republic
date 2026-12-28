import AegisCore
import simd

extension RegionalAtlas {
  public enum Structure: Sendable { case gate, rampart, courtyard, station, warehouse, tower, crane, hut, transitShed, freightStack, shop }
  public struct Site: Sendable {
    public let kind: Structure
    public let bounds: Bounds
    public let height: Float
    public var center: Point { (bounds.lower+bounds.upper)/2 }
  }
  public static let sangamShopCenter = Point(777, -1268)
  /// Both coupled cars occupy one footprint including end lamps and grab rails.
  /// Their bogies land on odd-metre sleeper centres between two crossing lanes.
  public static let sangamTrain: Bounds? = {
    guard landscape else { return nil }
    let homes = RegionalHomes.homes
    guard let left = homes.first(where: { $0.id == "regional.sangam.courtyard-03" }),
          let right = homes.first(where: { $0.id == "regional.sangam.courtyard-04" }) else { return nil }
    let x = ((left.outside.x+right.outside.x)*0.25).rounded()*2+1
    let center = Point(x,sangamRailZ), half = Point(11.9,1.60)
    return Bounds(center-half,center+half)
  }()
  public static let transitShedCenter = Point(2191,404)
  public static let sites: [Site] = {
    var result = [Site]()
    func add(_ kind: Structure,_ x: Float,_ z: Float,_ w: Float,_ d: Float,_ h: Float) {
      let c=Point(x,z), half=Point(w,d)/2
      result.append(Site(kind:kind,bounds:Bounds(c-half,c+half),height:h))
    }
    // Twin toll lodges just west of the Sangam crossing, facing the road and each other.
    for side: Float in [-1,1] {
      add(.gate,-1340,-1370+side*11,9,7,5.1)
      add(.rampart,-1342,-1370+side*34,3,40,4.6)
    }
    // Short curtain walls leave posted access at either end of the old town.
    for z: Float in [-1250,-1030] { add(.rampart,-2220,z,110,3,6.2) }
    for x: Float in [-2240,-2190,-2135] {
      for z: Float in [-1222,-1177] { add(.courtyard,x,z,25,17,7.4) }
    }
    for i in 0..<8 {
      let x=Float(i)
      add(.warehouse,1740+x*47,403+x*0.3,32,35,8)
      add(.tower,1010+x*58,210+Float(i%3)*23,23,25,19+Float((i*7)%6)*7)
      add(.courtyard,590+x*31,-1290-Float(i%2)*28,17,16,6.2)
    }
    for i in 0..<4 { add(.crane,1970+Float(i)*63,438,7,9,24) }
    add(.transitShed,transitShedCenter.x,transitShedCenter.y,11,21,5.7)
    add(.freightStack,2162,400,5.18,12.19,5.18)
    add(.station,720,-1264,66,15,6.2)
    add(.shop,sangamShopCenter.x,sangamShopCenter.y,12,10,4.4)
    for i in 0..<6 {
      add(.hut,1530+Float(i%3)*25,-1820-Float(i/3)*30,9,7,3.5)
    }
    return result
  }()
  public static func name(at p: Point) -> String {
    if CityPlan.bounds.contains(p) { return CityPlan.neighborhood(at:p) }
    if p.y < -2020 && p.x > 350 { return "Kesar Range" }
    if p.y > -415 && p.x < -1400 { return "Mangrove Estuary" }
    if p.x < -1250 && p.y < -630 { return "Western Heritage Quarter" }
    if p.y > -430 { return p.x>1450 ? "Sagar Harbour" : "Coastal City" }
    if p.x>250 && p.y < -1010 && p.y > -1580 { return "Sangam Rail Town" }
    return "Tributary Valley"
  }
}

extension RegionalAtlas {
  public struct Grove: Sendable {
    public let center: Point
    public let seed: UInt32
    public let mangrove: Bool
    public let eastern: Bool
    public var palm: Bool { eastern && seed % 5 < 2 }
  }
  private static let groveField = TerrainRelief(seed: 0x774b, wavelength: 135, octaves: 3)!

  private static func groveCandidate(_ cellX:Int,_ cellZ:Int) -> (Point,UInt32) {
    let h=UInt32(truncatingIfNeeded:cellX) &* 0x9e3779b9 ^ UInt32(truncatingIfNeeded:cellZ) &* 0x85ebca77
    let seed=(h ^ (h>>14)) &* 0xc2b2ae3d
    let p=Point(Float(cellX*32+5+Int(seed&15)),Float(cellZ*32+6+Int((seed>>12)&15)))
    return (p,seed)
  }

  // Only the low coastal plain between Varsha and the warehouse district.
  // Cache this fixed strip once so collision and lighting never rescan the roads.
  private static let eastCellsX = 10...63
  private static let eastCellsZ = -5...12
  private static let eastTrees: [Grove?] = {
    var trees = [Grove?]()
    trees.reserveCapacity(eastCellsX.count*eastCellsZ.count)
    for z in eastCellsZ {
      for x in eastCellsX {
        let (p,seed) = groveCandidate(x,z)
        let distance = carriageway(p).distance
        guard (325...2020).contains(p.x), (14.5...146).contains(distance),
              bank(p)>28, !sites.contains(where:{ $0.bounds.contains(p,margin:12) }),
              RegionalFootways.clear(p,radius:7) else {
          trees.append(nil)
          continue
        }
        // Sheltered windbreaks alternate with open fields. Thin the outer edge.
        let patch = groveField.sample(p) ?? 0
        let threshold = -0.25+0.36*simd_smoothstep(57,146,distance)
        let grouped = patch > threshold || seed%6 == 0
        trees.append(grouped ? Grove(center:p,seed:seed,mangrove:false,eastern:true) : nil)
      }
    }
    return trees
  }()

  /// Each 32 m cell owns at most one rooted tree. Collision and sector meshes use
  /// the same deterministic candidates, including cells across sector boundaries.
  public static func tree(cellX:Int,cellZ:Int) -> Grove? {
    if !rebuilt, eastCellsX.contains(cellX), eastCellsZ.contains(cellZ) {
      return eastTrees[(cellZ-eastCellsZ.lowerBound)*eastCellsX.count+cellX-eastCellsX.lowerBound]
    }
    let (p,seed) = groveCandidate(cellX,cellZ)
    if DenseCoast.enabled && (DenseCoast.neighborhood.contains(p,margin:4)
        || DenseCoast.approach.contains(p,margin:4)) { return nil }
    if landscape && RegionalFlyover.overlapsDeck(p, radius:6) { return nil }
    let mangrove = p.x < -1250 && p.y > -450
    if enhanced {
      let orchard = (-725 ... -175).contains(p.x) && (-1790 ... -1390).contains(p.y)
      let hillside = (-2780 ... -1890).contains(p.x) && (-1890 ... -1270).contains(p.y)
      let coastal = p.x < 1520 && p.y > 260
      if orchard || hillside || coastal || mangrove {
        let distance = bank(p)
        let tidal = mangrove && (-7...44).contains(distance)
        if CoastMarket.detailed && (1126...1242).contains(p.x) && (286...307).contains(p.y) { return nil }
        guard !CoastMarket.blocked(p,radius:5), bounds.contains(p,margin:-8), tidal || distance > 10,
              carriageway(p).distance > 24, !RegionalLandmarkPlan.blocked(p,radius:8),
              !sites.contains(where: { $0.bounds.contains(p,margin:12) }) else { return nil }
        let patch = groveField.sample(p) ?? 0
        // Leave open meadows between denser windbreaks and shoreline groves.
        if !tidal && patch < -0.22 && seed%5 != 0 { return nil }
        return Grove(center:p,seed:seed,mangrove:tidal,eastern:false)
      }
    }
    guard mangrove || (p.y < -1450 && p.x > 200 && seed%4==0) else { return nil }
    let bank=bank(p)
    guard mangrove ? (-7...34).contains(bank) : (bank>18 && ground(p)<500),
          carriageway(p).distance>17 else { return nil }
    return Grove(center:p,seed:seed,mangrove:mangrove,eastern:false)
  }
}
