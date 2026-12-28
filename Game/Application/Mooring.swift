import MonsoonMissions
import MonsoonWorld
import simd

/// A hanging line has one fixed reel on the launch and a second end which
/// comes off the quay cap. The hand works the free tail on the inland side.
enum Mooring {
  static func post(_ line: HarbourRun.Line) -> V3 {
    [line.bollard.x, RegionalAtlas.berthDeck + 0.61, line.bollard.y]
  }

  static func fairlead(_ line: HarbourRun.Line, launch: HarbourRun.LaunchPose) -> V3 {
    let c = launch.center, dx: Float = line == .stern ? -9 : 8
    let f = SIMD2(cos(launch.heading),sin(launch.heading))
    let p = c + f*dx + SIMD2(f.y,-f.x)*2.45
    return [p.x,RegionalAtlas.waterLevel(c)+1.63,p.y]
  }

  /// Positive Y is the unit link's axis. A cylinder keeps its circular
  /// section under independent longitudinal and transverse scaling.
  static func link(_ a: V3, _ b: V3, radius: Float) -> simd_float4x4? {
    let delta = b-a
    let length = simd_length(delta)
    guard (0.0001...20).contains(length), (0.001...0.05).contains(radius) else { return nil }
    let axis = delta/length
    let x = simd_normalize(simd_cross(axis,abs(axis.y) < 0.9 ? [0,1,0] : [0,0,1]))
    let z = simd_cross(x,axis)
    return simd_float4x4(columns:(V4(x*radius,0),V4(delta,0),V4(z*radius,0),V4(a,1)))
  }

  static func sag(_ a: V3, _ b: V3, depth: Float, at t: Float) -> V3 {
    a + (b-a)*t - [0,4*depth*t*(1-t),0]
  }

  static func movement(_ run: HarbourRun, hand: V3?) -> [simd_float4x4] {
    var links = [simd_float4x4]()
    if let end = run.handling, let hand {
      let post = post(end)
      let lift = simd_smoothstep(0.02,0.22,run.progress)
      let rope = post + [0,0.03,-0.19]
      let held = rope + (hand-rope)*lift
      let depth: Float = (1-simd_smoothstep(0.27,0.85,run.progress))*0.090
      var a = rope
      for i in 1...4 {
        let b = sag(rope,held,depth:depth*lift,at:Float(i)/4)
        if let turn = link(a,b,radius:0.024) { links.append(turn) }
        a = b
      }
    }
    if let end = run.lastReleased, run.releaseAge < 0.92 {
      let t = run.releaseAge/0.92
      let a = fairlead(end,launch:run.launch)
      let initial = post(end)
      let travel = simd_smoothstep(0,1,t)
      var b = initial + (a-initial)*travel
      b.y += sin(.pi*t)*0.44-4.9*t*t
      var prev = a
      for i in 1...10 {
        let p = sag(a,b,depth:0.50+0.32*travel,at:Float(i)/10)
        if let turn = link(prev,p,radius:0.035) { links.append(turn) }
        prev = p
      }
    }
    return links
  }
}
