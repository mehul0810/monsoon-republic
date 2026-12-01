import AegisCore
import simd

/// The handset is authored around Kavya's idle palm and shares the arm rig.
enum PhoneProp {
  static let center = V3(-0.242,0.798,0.163)
  static let across = simd_normalize(V3(-0.32,-0.947,0))
  static let lengthwise = V3(0,0,-1)
  static let facing = simd_normalize(simd_cross(across,lengthwise))
  static let bodySize = V3(0.073,0.146,0.010)
  static let screenSize = SIMD2<Float>(0.064,0.128)

  private static func outline(_ half: SIMD2<Float>, radius: Float) -> [SIMD2<Float>] {
    var points: [SIMD2<Float>] = []
    for corner in 0..<4 {
      let midpoint = (Float(corner)+0.5)*(.pi/2)
      let c = SIMD2<Float>(cos(midpoint) > 0 ? half.x-radius : radius-half.x,
                           sin(midpoint) > 0 ? half.y-radius : radius-half.y)
      for step in 0...3 {
        let a = (Float(corner)+Float(step)/3)*(.pi/2)
        points.append(c + SIMD2<Float>(cos(a),sin(a))*radius)
      }
    }
    return points
  }

  static func mesh() -> QuarterStreetscape {
    var kit = QuarterStreetscape()
    let half = SIMD2<Float>(bodySize.x,bodySize.y)/2
    let outside = outline(half,radius:0.008)
    let bevel = outline(half-SIMD2<Float>(repeating:0.0015),radius:0.0065)
    let rear = center.z-bodySize.z/2, front = center.z+bodySize.z/2
    let rim: V3 = [0.045,0.050,0.052]
    for i in outside.indices {
      let j = (i+1)%outside.count
      func point(_ p: SIMD2<Float>, _ z: Float) -> V3 { center + across*p.x + lengthwise*p.y + facing*(z-center.z) }
      kit.quad(point(outside[i],rear+0.0015),point(outside[j],rear+0.0015),
               point(outside[j],front-0.0015),point(outside[i],front-0.0015),.painted,rim)
      kit.quad(point(outside[i],front-0.0015),point(outside[j],front-0.0015),
               point(bevel[j],front),point(bevel[i],front),.painted,[0.11,0.12,0.12])
      kit.quad(point(outside[j],rear+0.0015),point(outside[i],rear+0.0015),
               point(bevel[i],rear),point(bevel[j],rear),.painted,rim)
      kit.batches[.painted,default:[]] += [center + facing*(rear-center.z),point(bevel[j],rear),point(bevel[i],rear)].map {
        QuarterVertex($0,-facing,[0,0],rim)
      }
      kit.batches[.painted,default:[]] += [center + facing*(front-center.z),point(bevel[i],front),point(bevel[j],front)].map {
        QuarterVertex($0,facing,[0,0],rim)
      }
    }

    // The emissive screen is a separate, rounded surface with normalised UVs.
    let glass = outline(screenSize/2,radius:0.005)
    let screenZ = front+0.0005
    let normal = facing, tint = V3(1,1,1)
    func screenVertex(_ p: SIMD2<Float>) -> QuarterVertex {
      // The raised handset rotates through the arm and wrist, so the
      // high end in bind space becomes the bottom of its held screen.
      let uv = simd_clamp(SIMD2<Float>(0.5-p.x/screenSize.x,0.5-p.y/screenSize.y),
                          .zero,SIMD2(repeating:1))
      return QuarterVertex(center + across*p.x + lengthwise*p.y + facing*(screenZ-center.z),normal,uv,tint)
    }
    for i in glass.indices {
      let j = (i+1)%glass.count
      kit.batches[.phoneScreen,default:[]] += [
        screenVertex(.zero),screenVertex(glass[i]),screenVertex(glass[j])
      ]
    }
    return kit
  }
}
