import MonsoonWorld
import simd

/// Shared procedural receiving pose. The same local shoulder, angle and side
/// are passed to the vertex shader and used to place the guest's tea cup.
enum BungalowNeighborMotion {
  // Bind pivots drive the shader. The palm center is measured from the
  // corresponding skinned vertices over the baked idle cycle.
  private struct Hand {
    let shoulder, elbow, idlePalm: SIMD3<Float>
    let bindHeight, curl, pitch: Float
  }

  private static let hands: [Hand] = [
    .init(shoulder:[-0.19293,1.38242,-0.09204],elbow:[-0.20688,1.18318,-0.10599],
          idlePalm:[-0.25420,0.83548,0.11655],bindHeight:0.79584,curl:0.10816,pitch:0.330),
    .init(shoulder:[-0.16490,1.32774,-0.08840],elbow:[-0.17906,1.12550,-0.10256],
          idlePalm:[-0.20611,0.82318,0.08734],bindHeight:0.79629,curl:0.16170,pitch:0.460),
    .init(shoulder:[-0.18966,1.35891,-0.09048],elbow:[-0.20376,1.15747,-0.10458],
          idlePalm:[-0.24521,0.80870,0.11263],bindHeight:0.77920,curl:0.21257,pitch:0.396),
  ]
  // Calibrated to the giver’s cup height in the contact frames of giveCup.
  static func elbowPitch(_ neighbor: BungalowNeighbors.Person) -> Float { hands[neighbor.appearance].pitch }
  static func palmHeight(_ neighbor: BungalowNeighbors.Person) -> Float { hands[neighbor.appearance].bindHeight }
  private static func rotate(_ point: SIMD3<Float>, around pivot: SIMD3<Float>, pitch: Float, roll: Float) -> SIMD3<Float> {
    var d = point-pivot
    let cp = cos(pitch), sp = sin(pitch)
    d = [d.x,cp*d.y-sp*d.z,sp*d.y+cp*d.z]
    let cr = cos(roll), sr = sin(roll)
    return pivot + [cr*d.x+sr*d.y,cr*d.y-sr*d.x,d.z]
  }
  static func localHand(_ neighbor: BungalowNeighbors.Person) -> SIMD3<Float> {
    let j = hands[neighbor.appearance]
    let offset = SIMD3<Float>(0,-0.35*neighbor.seatAmount,0)
    let w = neighbor.handReach
    let shoulder = j.shoulder+offset, elbow = j.elbow+offset
    let palm = j.idlePalm+offset+SIMD3<Float>(0,0.022*j.curl*w,0.036*j.curl*w)
    let movedPalm = rotate(palm,around:shoulder,pitch:-0.40*w,roll:0.10*w)
    let movedElbow = rotate(elbow,around:shoulder,pitch:-0.40*w,roll:0.10*w)
    return rotate(movedPalm,around:movedElbow,pitch:-j.pitch*w,roll:0)
  }
  static func receivingHand(neighbor: BungalowNeighbors.Person) -> (position: SIMD3<Float>, heading: Float) {
    let p = localHand(neighbor)
    let angle = Float.pi - neighbor.heading
    let c = cos(angle), s = sin(angle)
    let world = SIMD3<Float>(neighbor.position.x - 0.48*neighbor.seatAmount + c*p.x + s*p.z,
      QuarterSession.floor(at:neighbor.position, layout:KavyaBungalow.layout) + p.y,
      neighbor.position.y - s*p.x + c*p.z)
    return (world,neighbor.heading)
  }
}
