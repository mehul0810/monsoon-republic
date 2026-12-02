import simd

/// Reused local-space meshes; session state decides where each object appears.
enum BungalowTeaVisual: CaseIterable {
  case mintPot, mint, kettle, kettleOpen, cup, tray, steam, fillWater

  func mesh() -> QuarterStreetscape {
    var kit = QuarterStreetscape()
    func ring(_ center: V3, _ lower: Float, _ upper: Float, _ radius: Float,
              _ finish: QuarterStreetscape.Finish, _ color: V3) {
      for i in 0..<16 {
        let a = Float(i) * 2 * .pi / 16, b = Float(i + 1) * 2 * .pi / 16
        let p = V3(cos(a)*radius,0,sin(a)*radius), q = V3(cos(b)*radius,0,sin(b)*radius)
        kit.quad(center+p+V3(0,lower,0),center+q+V3(0,lower,0),
                 center+q+V3(0,upper,0),center+p+V3(0,upper,0),finish,color)
      }
    }
    func disc(_ center: V3, _ radius: Float, _ finish: QuarterStreetscape.Finish, _ color: V3) {
      for i in 0..<16 {
        let a = Float(i) * 2 * .pi / 16, b = Float(i + 1) * 2 * .pi / 16
        let p = V3(cos(a)*radius,0,sin(a)*radius), q = V3(cos(b)*radius,0,sin(b)*radius)
        kit.quad(center,center+p,center+q,center,finish,color)
      }
    }
    switch self {
    case .mintPot:
      let soil: V3 = [0.19,0.12,0.067]
      kit.bungalowRoundedBox([0,0.12,0],[0.42,0.24,0.34],radius:0.025,finish:.bungalowCeramic,color:[0.47,0.34,0.25])
      kit.box([0,0.25,0],[0.36,0.025,0.28],.painted,soil)
    case .mint:
      for i in 0..<7 {
        let a = Float(i)*2.399, x = cos(a)*0.095, z = sin(a)*0.075
        let base = V3(x,0.26,z), top = base + V3(x*0.45,0.20+Float(i%3)*0.025,z*0.45)
        let side = V3(0.006,0,0)
        kit.quad(base-side,base+side,top+side,top-side,.painted,[0.16,0.27,0.10])
        let leafSide = V3(cos(a)*0.065,0,sin(a)*0.065)
        let middle = top - V3(0,0.045,0)
        kit.quad(middle,middle+leafSide+V3(0,0.015,0),top+leafSide*0.85,top,.gardenLeaf,[0.20,0.38,0.12])
        kit.quad(middle,middle-leafSide+V3(0,0.01,0),top-leafSide*0.85,top,.gardenLeaf,[0.16,0.33,0.10])
      }
    case .kettle, .kettleOpen:
      let body: V3 = [0.41,0.43,0.42]
      ring(.zero,0,0.20,0.12,.metal,body)
      if self == .kettle {
        disc([0,0.20,0],0.12,.metal,[0.50,0.51,0.48])
        ring([0,0.20,0],0,0.025,0.047,.painted,[0.12,0.13,0.12])
      }
      kit.box([0.14,0.14,0],[0.11,0.05,0.065],.metal,body)
      kit.box([-0.12,0.23,0],[0.028,0.13,0.035],.painted,[0.10,0.11,0.10])
      kit.box([0.02,0.29,0],[0.30,0.028,0.035],.painted,[0.10,0.11,0.10])
      kit.box([0.14,0.24,0],[0.028,0.10,0.035],.painted,[0.10,0.11,0.10])
    case .cup:
      ring(.zero,0,0.085,0.045,.bungalowCeramic,[0.86,0.84,0.77])
      disc([0,0.082,0],0.039,.tea,[0.35,0.19,0.075])
      kit.box([0.059,0.045,0],[0.035,0.012,0.018],.bungalowCeramic,[0.86,0.84,0.77])
      kit.box([0.073,0.035,0],[0.012,0.037,0.018],.bungalowCeramic,[0.86,0.84,0.77])
    case .tray:
      kit.bungalowRoundedBox([0,0,0],[0.39,0.025,0.26],radius:0.025,finish:.wood,color:[0.35,0.23,0.13])
    case .fillWater:
      let color: V3 = [0.70,0.84,0.90]
      let a: V3 = [0,0,0], b: V3 = [0,-0.19,0]
      kit.quad(a+V3(-0.011,0,0),b+V3(-0.011,0,0),b+V3(0.011,0,0),a+V3(0.011,0,0),.bungalowWater,color)
      kit.quad(a+V3(0,0,-0.011),b+V3(0,0,-0.011),b+V3(0,0,0.011),a+V3(0,0,0.011),.bungalowWater,color)
    case .steam:
      // Soft, translucent tapered planes, moved gently in the renderer.
      let color: V3 = [0.73,0.76,0.75]
      for i in 0..<3 {
        let x=Float(i-1)*0.035, h=0.18+Float(i%2)*0.06
        kit.quad([x-0.016,0,0],[x+0.016,0,0],[x+0.025,h,0],[x-0.004,h,0],.cupGlass,color)
        kit.quad([x,0,-0.016],[x,0,0.016],[x+0.02,h,0.025],[x+0.02,h,-0.004],.cupGlass,color)
      }
    }
    return kit
  }
}
