import AegisCore
import simd

/// Temporary, game-owned home plot. All dimensions are metres. The original
/// region is not modified; this layout is selected only by the home play mode.
public enum KavyaBungalow {
  public static let plot = Bounds([35, -22], [65, 21])
  public static let house = Bounds([41, -8], [59, 8])
  /// The rug top is 0.078 m after the common bedroom-bed transform.
  public static let bedroomRug = Bounds([42.635, 4.90], [45.975, 7.66])
  public static func interiorFloor(at point: SIMD2<Float>) -> Float? {
    guard house.contains(point) else { return nil }
    return bedroomRug.contains(point) ? 0.078 : 0.061
  }
  public static let frontDoor = Bounds([49, -8], [51, -7.8])
  public static let backDoor = Bounds([49, 7.8], [51, 8])
  /// Top surface of the front canopy, also used for weather shelter.
  public static let verandaRoof = Bounds([44.25, -10.15], [55.75, -7.95])
  public static let verandaRoofTop: Float = 2.84
  public static let pool = Bounds([52, 11], [59, 17])
  public static let wardrobe = Bounds([43.0, 3.1], [46.0, 3.8])
  public static let wardrobeExtension = Bounds([41.22, 3.1], [43.0, 3.8])
  public static let bed = Bounds([43.275, 5.75], [45.325, 7.8])
  public static let bedsideTables: [Bounds] = [42.915, 45.675].map { x in
    Bounds([x - 0.25, 7.075], [x + 0.25, 7.625])
  }
  public static let toilet = Bounds([56.7, 5.8], [57.65, 7.2])
  public static let washbasin = Bounds([53.0, 6.95], [54.3, 7.7])
  public static let showerScreen = Bounds([57.6, 5.32], [58.80, 5.36])

  /// The rear bedroom opening leads through a private vestibule to the bathroom.
  /// Visual wall geometry and navigation share these same wall bounds.
  public static let walls: [Bounds] = [
    Bounds([41,-8],[49,-7.8]), Bounds([51,-8],[59,-7.8]),
    Bounds([41,7.8],[49,8]), Bounds([51,7.8],[59,8]),
    Bounds([41,-8],[41.2,-3]), Bounds([41,-1],[41.2,8]),
    Bounds([58.8,-8],[59,8]),
    Bounds([48.7,-7.8],[48.9,-5.4]), Bounds([48.7,-3.4],[48.9,2]),
    Bounds([48.7,4],[48.9,5.4]), Bounds([48.7,7.3],[48.9,7.8]),
    Bounds([51.1,-7.8],[51.3,-5.4]), Bounds([51.1,-3.4],[51.3,5.4]),
    Bounds([51.1,7.3],[51.3,7.8]),
    Bounds([48.9,4.25],[51.1,4.45]),
    Bounds([41.2,-0.1],[48.7,0.1]), Bounds([51.3,-0.1],[58.8,0.1]),
  ]
  public static let sofa = Bounds([41.5,-6.8],[42.7,-3.4])
  public static let coffeeTable = Bounds([44,-5.4],[45.4,-4.4])
  public static let televisionConsole = Bounds([47.35,-1.19],[48.45,-0.81])
  public static let verandaColumns: [Bounds] = [44.7,55.3].map { x in
    Bounds([x-0.155,-10.055],[x+0.155,-9.745])
  }
  public static let approachBeds: [Bounds] = [
    Bounds([44.55,-13.45],[47.18,-12.43]), Bounds([52.85,-13.20],[55.58,-12.18]),
  ]
  public static let planters: [Bounds] = [Float(37.5),39,61,62.5].flatMap { x in
    [Float(-14),12,18].map { z in Bounds([x-0.35,z-0.35],[x+0.35,z+0.35]) }
  }
  public static let kitchenCounter = Bounds([53,-7.65],[58.6,-6.65])
  public static let kitchenIsland = Bounds([54,-4.7],[56,-3.8])
  /// Wall-mounted cabinets are included in walking/camera collision because
  /// their lower edge overlaps a standing character's height.
  public static let kitchenWallCabinet = Bounds([58.32,-5.8],[58.8,-2.2])
  public static let furniture = [sofa,coffeeTable,televisionConsole,kitchenCounter,kitchenIsland,kitchenWallCabinet,bed,wardrobe,wardrobeExtension,toilet,washbasin,showerScreen] + bedsideTables
  // Walking stops at the coping. The swim routine crosses at its west entry.
  public static let poolEdge: [Bounds] = [
    Bounds([51.9,10.9],[59.1,11.1]), Bounds([51.9,16.9],[59.1,17.1]),
    Bounds([51.9,11.1],[52.1,16.9]), Bounds([58.9,11.1],[59.1,16.9]),
  ]
  public static let sideGarden = Bounds([35.15,-0.6],[37.5,9.8])
  public static let start = SIMD2<Float>(50,-14)
  public static let wardrobeApproach = SIMD2<Float>(44.5,4.55)
  public static let layout = StreetLayout(footprint: plot, buildings: [sideGarden] + walls + furniture + verandaColumns + approachBeds + planters + poolEdge,
    playerStart: start, carStart: [2000,2000], goal: [2000,2000])

  public static func isLayout(_ layout: StreetLayout) -> Bool { layout.footprint == plot }
  public static func place(at p: SIMD2<Float>) -> String {
    if !house.contains(p) { return p.y < -8 ? "Front garden" : "Backyard" }
    if p.x < 48.7 { return p.y < 0 ? "Living room" : "Bedroom" }
    if p.x > 51.3 { return p.y < 0 ? "Kitchen" : "Bathroom" }
    return "Hall"
  }
}
