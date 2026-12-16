import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Local zero is the middle of the threshold. Keep the display cases flush
  /// with the front wall and put all other furniture outside the walking aisle.
  mutating func marketShop(_ origin: V3, roof: Float, silk: Bool) {
    let wood = silk ? V3(0.22,0.073,0.041) : V3(0.112,0.066,0.039)
    let brass = V3(0.72,0.48,0.19), plaster = V3(0.74,0.64,0.48)
    let accent = silk ? V3(0.37,0.048,0.099) : V3(0.054,0.166,0.145)
    let light = silk ? V3(1,0.79,0.61) : V3(0.93,0.85,0.68)
    func part(_ p: V3, _ extent: V3, _ finish: Finish, _ tint: V3) {
      box(origin+p,extent,finish,tint)
    }
    part([0,(roof+3.05)*0.5,-4.1],[9.9,roof-3.05,7.8],.limeRender,plaster)
    part([0,1.025,-7.85],[9.9,4.05,0.30],.plaster,plaster)
    part([0,-0.51,-4],[9.9,1,8],.cement,wood)
    quad(origin+[-4.7,0,-7.7],origin+[-4.7,0,0],origin+[4.7,0,0],origin+[4.7,0,-7.7],
         .shopFloor,silk ? V3(0.65,0.46,0.32) : V3(0.33,0.40,0.36))
    part([0,2.785,-0.1],[9.4,0.53,0.2],.wood,wood)
    part([0,2.64,0.018],[9.35,0.047,0.045],.metal,brass)
    for side: Float in [-1,1] {
      part([side*4.825,1.025,-3.95],[0.25,4.05,7.5],.plaster,plaster)
      part([side*1.53,1.26,-0.09],[0.16,2.52,0.18],.wood,wood)
      // Splayed reveal catches highlights on both sides of the opening.
      let edge = origin+V3(side*1.45,0,-0.02)
      let bevel = V3(side*0.045,0,0.052), up = V3(0,2.52,0)
      if side > 0 {
        quad(edge,edge+bevel,edge+bevel+up,edge+up,.metal,brass)
      } else {
        quad(edge,edge+up,edge+up+bevel,edge+bevel,.metal,brass)
      }
      let u = side*3.16
      part([u,0.31,-0.1],[3.10,0.62,0.2],.painted,accent)
      part([u,0.64,-0.04],[3.14,0.07,0.29],.wood,wood)
      part([u,1.60,-0.025],[0.055,1.85,0.07],.metal,brass)
      let a = origin+V3(u-1.55,0.66,-0.079), w = V3(3.1,0,0), h = V3(0,1.86,0)
      quad(a,a+w,a+w+h,a+h,.displayGlass,[0.67,0.78,0.79])
      // Hand-bound editions and samples sit within the thickness of the glazing reveal.
      for j in 0..<4 {
        let center = u+Float(j)*0.68-1.02
        let height = Float(j%3)*0.095 + (silk ? 0.89 : 0.39)
        let pigment = j.isMultiple(of:2) ? accent : wood*1.9
        if silk && RegionalAtlas.CoastMarket.silkStudy {
          silkWindow(origin,center:center,index:j,side:side)
        } else if silk {
          part([center,2.525-height/2,-0.16],[0.47,height,0.048],.painted,pigment)
          part([center,2.59-height,-0.16],[0.472,0.06,0.068],.painted,brass)
          let a = origin+V3(center,2.35-height/2,-0.122)
          let dx = V3(0.146,0,0), dy = V3(0,0.136,0)
          quad(a-dx,a-dy,a+dx,a+dy,.painted,plaster)
        } else {
          part([center,0.674+height/2,-0.153],[0.34,height,0.076],.painted,pigment)
          part([center,0.56+height,-0.11],[0.22,0.047,0.015],.painted,brass)
          part([center-0.135,0.674+height/2,-0.109],[0.03,height,0.017],.painted,plaster)
        }
      }
      // Two rows of recessed lights with dark timber pelmets.
      for k in 0..<3 {
        let depth = -1.18-Float(k)*2.37
        part([side*2.36,2.99,depth],[2.76,0.12,0.33],.wood,wood)
        part([side*2.36,2.917,depth],[2.61,0.035,0.214],.lampDiffuser,light)
      }
      part([side*4.16,0.35,-3.22],[1.0,0.7,5.74],.wood,wood)
      part([side*4.16,0.714,-3.22],[1.09,0.063,5.84],.metal,brass)
      marketStock(origin+[side*4.53,0.76,-3.22],facing:[-side,0,0],silk:silk,span:5.45)
    }
    part([0,0.35,-6.87],[8.5,0.7,1.63],.painted,accent)
    part([0,0.704,-6.87],[8.65,0.085,1.75],.wood,wood)
    part([0,2.72,-7.12],[8.69,0.17,1.16],.wood,wood)
    part([0,2.61,-6.61],[8.46,0.056,0.11],.lampDiffuser,light)
    if RegionalAtlas.CoastMarket.surfaceStudy { marketProps(origin,silk:silk) }
    marketStock(origin+[0,0.76,-7.53],facing:[0,0,1],silk:silk,span:8.4)
  }

  /// Local axes keep the same shelving and fabric construction on all three walls.
  private mutating func marketStock(_ root: V3, facing: V3, silk: Bool, span: Float) {
    let right = V3(facing.z,0,-facing.x)
    func p(_ u: Float, _ y: Float, _ d: Float) -> V3 { root + right*u + V3(0,y,0) + facing*d }
    let shades: [V3] = [[0.46,0.042,0.048],[0.06,0.20,0.23],[0.76,0.42,0.095],
                        [0.122,0.104,0.22],[0.62,0.26,0.19],[0.16,0.34,0.19],[0.64,0.54,0.31]]
    let gilt = V3(0.88,0.62,0.23), walnut = V3(0.19,0.087,0.041)
    let start = -span*0.5
    let seed = facing.x < 0 ? 3 : facing.x > 0 ? 1 : 5
    func board(_ u: Float, _ y: Float, _ width: Float, _ height: Float) {
      box(p(u,y,0.18),abs(right)*width+abs(facing)*0.68+V3(0,height,0),.wood,walnut)
    }
    if silk {
      board(0,1.76,span,0.085)
      let count = span > 6 ? 9 : 6
      let pitch = span/Float(count)
      for i in 0..<count {
        let tint = shades[(seed+i*3)%shades.count]
        let hem = 0.07 + Float((i+seed)%3)*0.08
        if RegionalAtlas.CoastMarket.silkStudy {
          let foot = p(start+pitch*(Float(i)+0.5),hem,0.38)
          brocade(foot,facing:facing,width:pitch*0.95,height:1.73-hem,
                   amplitude:0.095,phase:Float(i+seed),pigment:tint)
          continue
        }
        // Unequal folds break the reflection across the hanging lengths.
        for fold in 0..<5 {
          func point(_ k: Int, _ y: Float) -> V3 {
            let u = start+pitch*(Float(i)+0.025+Float(k)*0.189)
            return p(u,y,0.38+0.09*sin(Float(k)*2.43+Float(i)))
          }
          func band(_ lo: Float, _ hi: Float, _ pigment: V3) {
            quad(point(fold,lo),point(fold+1,lo),point(fold+1,hi),point(fold,hi),.painted,pigment)
          }
          band(hem,hem+0.085,tint*0.67)
          band(hem+0.085,hem+0.145,gilt)
          band(hem+0.145,1.73,tint)
        }
      }
    } else {
      box(p(0,0.9,-0.06),abs(right)*span+abs(facing)*0.07+V3(0,1.8,0),.wood,walnut*0.32)
      for k in 0...4 { board(0,Float(k)*0.45,span,0.047) }
      let bays = span > 6 ? 6 : 4
      for k in 0...bays { board(start+span*Float(k)/Float(bays),0.89,0.078,1.83) }
      let pitch = span/Float(bays)
      // Backs sit in shadow. Spine, uneven fore-edge and foil stamp face the aisle.
      for row in 0..<4 {
        let bottom = Float(row)*0.45+0.024
        for i in 0..<(bays*5) {
          let n = i*31+row*17+seed
          let u = start+Float(i/5)*pitch+0.055+Float(i%5)*(pitch-0.11)/5
          let w = (pitch-0.11)/5-0.009, h = 0.27+Float(n%7)*0.021
          let d = 0.415+Float(n%4)*0.019
          let a = p(u,bottom,d), b = a+right*w, up = V3(0,h,0)
          quad(a,b,b+up,a+up,.painted,shades[n%shades.count])
          let back = -facing*0.215
          quad(a+up,b+up,b+up+back,a+up+back,.painted,[0.71,0.61,0.42])
          guard n%3 == 0 else { continue }
          let label = a+right*0.031+up*0.69+facing*0.006
          let strip = right*(w-0.062), rise = V3(0,0.034,0)
          quad(label,label+strip,label+strip+rise,label+rise,.painted,gilt)
        }
      }
    }
  }

  /// Six shopkeepers' different parapets, with coping and repeated reliefs.
  mutating func marketCrown(_ origin: V3, roof: Float, index: Int) {
    let rhythm = [5,7,0,0,6,8,4,9]
    guard rhythm.indices.contains(index), rhythm[index] > 0 else { return }
    let count = rhythm[index]
    let width = 9.4/Float(count)
    let color: [V3] = [[0.046,0.24,0.21],[0.64,0.32,0.087],.zero,.zero,
                       [0.105,0.28,0.35],[0.51,0.18,0.12],[0.12,0.31,0.18],[0.36,0.16,0.097]]
    for j in 0..<count {
      let x = -4.7+width*(Float(j)+0.5)
      let t = Float(j)/Float(count-1)
      let rise: Float
      switch index {
      case 0, 7: rise = 0.17 + 0.93*sin(t * .pi)
      case 1, 5: rise = j.isMultiple(of:2) ? 0.83 : 0.28
      default: rise = 0.18+0.86*abs(t*2-1)
      }
      let center = origin+V3(x,roof+0.6,-0.26)
      box(center+[0,rise/2,0],[width-0.065,rise,0.26],.limeRender,color[index])
      box(center+[0,rise,0],[width-0.018,0.11,0.38],.castConcrete,[0.68,0.55,0.37])
      box(center+[0,rise*0.5,0.154],[width*0.69,rise*0.52,0.064],.painted,color[index]*0.55)
    }
  }
}
