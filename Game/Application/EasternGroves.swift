import AegisCore
import MonsoonWorld
import simd

/// Near-field checks for the ordinary Varsha–Sagar road. A tree belongs to
/// the same 32 m cell used by walking collision and sector generation.
enum EasternGroves {
  static func nearby(_ p: SIMD2<Float>) -> Bool {
    !RegionalAtlas.rebuilt && (290...2055).contains(p.x) && (-195...450).contains(p.y)
  }

  private static func visit(_ p: SIMD2<Float>, _ body: (RegionalAtlas.Grove) -> Void) {
    let x = Int(floor(p.x/32)), z = Int(floor(p.y/32))
    for j in z-1...z+1 {
      for i in x-1...x+1 {
        if let g = RegionalAtlas.tree(cellX:i,cellZ:j), g.eastern { body(g) }
      }
    }
  }

  /// The nearest cell boundary is at least 5 m from any trunk axis, so
  /// testing the car's own cell covers its entire 2.37 m half-diagonal.
  static func blocksCar(_ car: Pose) -> Bool {
    let p = car.position
    guard nearby(p),
          let tree = RegionalAtlas.tree(cellX:Int(floor(p.x/32)),cellZ:Int(floor(p.y/32))),
          tree.eastern else { return false }
    let f = car.forward, d = tree.center-p
    let local = SIMD2(simd_dot(d,[-f.y,f.x]),simd_dot(d,f))
    let outside = simd_max(abs(local)-[0.90,2.18],.zero)
    return simd_length_squared(outside) <= 0.42*0.42
  }

  static func clearEye(anchor: SIMD2<Float>, target: V3, eye: V3, blockers: [Bounds]) -> V3 {
    guard nearby(anchor) else { return eye }
    var trunks = [CameraOccluders.Volume]()
    let origin = V3(anchor.x,0,anchor.y)
    let reach = simd_distance(eye,target)+1
    visit(anchor) { tree in
      let d = tree.center-anchor
      guard simd_length_squared(d) < reach*reach else { return }
      let y = RegionalAtlas.meshGround(tree.center)
      if let trunk = CameraOccluders.Volume(lower:[d.x-0.42,y-0.35,d.y-0.42],
                                            upper:[d.x+0.42,y+8,d.y+0.42]) {
        trunks.append(trunk)
      }
    }
    guard !trunks.isEmpty, let volumes = CameraOccluders(trunks,origin:origin) else { return eye }
    return FollowCamera.clearEye(anchor:anchor,target:target,eye:eye,
                                 blockers:blockers,occluders:volumes)
  }

  /// Broad grass, darker soil under clustered crowns and lighter stubble.
  /// One world-space lookup per terrain vertex, including the sector rim.
  static func soil(at p: SIMD2<Float>, base: V3) -> V3 {
    guard nearby(p) else { return base }
    let fade = simd_smoothstep(284,380,p.x)*(1-simd_smoothstep(1900,2050,p.x))
      * simd_smoothstep(-190,-80,p.y)*(1-simd_smoothstep(350,433,p.y))
      * simd_smoothstep(30,65,RegionalAtlas.bank(p))
    guard fade > 0 else { return base }
    let rows = sin(p.x/23+p.y/17+sin(p.y/26))
    let rain = cos(p.y/46-p.x/37+0.7*rows)
    let wet = simd_smoothstep(-0.78,0.71,0.58*rain + 0.42*rows)
    let dryField = V3(0.25,0.246,0.082)
    let grass = dryField + (V3(0.045,0.104,0.025)-dryField)*wet
    var cover: Float = 0
    visit(p) { tree in
      let r: Float = tree.palm ? 10 : 16
      cover = max(cover,1-simd_smoothstep(1,r,simd_distance(p,tree.center)))
    }
    return base+(grass*(1-0.62*cover)-base)*fade
  }
}
