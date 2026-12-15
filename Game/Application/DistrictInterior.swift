import AegisCore
import simd

extension QuarterStreetscape {
  /// Varsha's service end. Every low fitting stands on the existing stone
  /// slab or sits inside the rear wall's 25 mm finish allowance.
  mutating func districtInterior() {
    let teak = V3(0.262,0.101,0.039)
    let shadow = V3(0.059,0.029,0.015)
    let brass = V3(0.73,0.394,0.114)
    let zinc = V3(0.51,0.527,0.489)
    let enamel = V3(0.015,0.162,0.147)
    let saffron = V3(0.72,0.182,0.019)
    let paper = V3(0.88,0.789,0.567)

    // Vermilion thumb pad and ferrules share the existing animated tap
    // transform, including the return stroke. The spout stays fixed.
    box([19.643,1.300,4.25],[0.048,0.041,0.052],.tapLever,saffron)
    for x: Float in [19.625,19.659] {
      box([x,1.300,4.25],[0.005,0.045,0.056],.tapLever,brass)
    }

    // Teak bakery case. Two open tiers with removable steel trays, inset
    // backing, a rolled brass guard, painted fascia and paper labels.
    box([20.283,1.353,7.11],[0.028,0.62,1.33],.painted,enamel)
    for z: Float in [6.453,7.767] {
      for x: Float in [19.743,20.296] {
        box([x,1.339,z],[0.045,0.668,0.047],.wood,teak)
        box([x,1.036,z],[0.052,0.062,0.053],.metal,brass)
      }
      for y: Float in [1.168,1.45] {
        box([20.019,y,z],[0.518,0.012,0.013],.metal,brass)
      }
    }
    for y: Float in [1.079,1.361] {
      box([20.019,y-0.024,7.11],[0.609,0.048,1.257],.wood,teak)
      box([19.714,y-0.021,7.11],[0.009,0.011,1.255],.metal,brass)
      box([19.742,y+0.043,7.11],[0.009,0.012,1.271],.metal,brass)
      for z: Float in [6.8,7.42] {
        box([20.021,y+0.006,z],[0.449,0.012,0.567],.metal,zinc)
        for side: Float in [-1,1] {
          box([20.021,y+0.02,z+side*0.28],[0.45,0.02,0.008],.metal,zinc)
          box([20.021+side*0.221,y+0.02,z],[0.008,0.02,0.55],.metal,zinc)
        }
        box([19.704,y-0.022,z],[0.012,0.061,0.194],.painted,paper)
        bakeryInk(y < 1.2 ? "KHARI" : "BUN", at:[19.697,y-0.022,z], pitch:0.0054, color:shadow)
        // Stacked, flaky khari below and browned pav with a pale heel above.
        for row in 0..<3 {
          for col in 0..<4 {
            let x = 19.88+Float(row)*0.14
            let p = z-0.195+Float(col)*0.13
            let crust = V3(0.625,0.216,0.047)*(0.85+0.087*Float((row+col)%4))
            if y < 1.2 {
              let count = 2+(row+col)%3
              for k in 0..<count {
                let center = V3(x+Float(k%2)*0.006,y+0.026+Float(k)*0.028,p)
                box(center,[0.115,0.028,0.089],.painted,crust)
                box(center+V3(-0.058,0,0),[0.003,0.008,0.082],.painted,paper*0.76)
              }
            } else if row != 0 || col != 1 {
              let base = V3(x,y+0.012,p)
              let profile: [(Float,Float)] = [(0.049,0),(0.061,0.031),(0.056,0.054),(0.034,0.066)]
              for k in 1..<profile.count {
                bakeryBand(base,profile[k-1],profile[k],.painted,k == 1 ? paper*0.8 : crust, sides:8)
              }
              bakeryCap(base,0.034,0.066,.painted,crust*0.89,sides:8)
            }
          }
        }
      }
    }
    box([20.018,1.664,7.11],[0.643,0.046,1.42],.wood,teak)
    box([19.715,1.589,7.11],[0.03,0.104,1.392],.painted,enamel)
    bakeryInk("VARSHA BAKERY",at:[19.699,1.589,7.11],pitch:0.011,color:paper)
    box([19.706,1.535,7.11],[0.022,0.009,1.395],.metal,brass)

    // Three nested stainless tiffin boxes and a sprung bail.
    let base = V3(19.94,1.005,8.147)
    for k in 0..<3 {
      let h = Float(k)*0.081
      bakeryBand(base,(0.096,h),(0.108,h+0.07),.metal,zinc)
      bakeryBand(base,(0.108,h+0.07),(0.108,h+0.081),.metal,brass)
      bakeryBand(base,(0.108,h+0.081),(0.096,h+0.081),.metal,zinc)
    }
    bakeryCap(base,0.096,0.243,.metal,zinc)
    for side: Float in [-1,1] {
      box(base+[0,0.162,side*0.112],[0.032,0.324,0.01],.metal,zinc)
      box(base+[0,0.203,side*0.119],[0.042,0.056,0.009],.metal,brass)
    }
    box(base+[0,0.324,0],[0.033,0.012,0.236],.metal,zinc)
    box(base+[0,0.324,0],[0.043,0.028,0.135],.wood,shadow)

    // Folded, striped tea towel on the free end of the slab.
    for k in 0..<3 {
      let x = 19.91+Float(k)*0.007
      let y = 1.012+Float(k)*0.014
      box([x,y,2.827],[0.408,0.014,0.339],.painted,paper)
    }
    for z: Float in [2.706,2.722,2.923,2.939] {
      box([19.924,1.048,z],[0.406,0.002,0.009],.painted,enamel)
    }

    // Enamel tea advertisement on the blank end bay beyond the transom.
    let wall: Float = 22 - StreetInterior.wallThickness
    box([wall-0.008,1.99,1.17],[0.016,1.34,1.26],.wood,teak)
    box([wall-0.019,1.99,1.17],[0.006,1.257,1.182],.painted,saffron)
    for y: Float in [1.42,2.56] {
      box([wall-0.023,y,1.17],[0.002,0.014,1.09],.painted,paper)
    }
    for (word,y) in [("VARSHA",Float(2.35)),("MASALA",2.0),("CHAI",1.65)] {
      bakeryInk(word,at:[wall-0.024,y,1.17],pitch:0.028,color:paper)
    }

    // Spun shades above both ends of the stone slab reuse the existing
    // warm diffuser material. They introduce no additional light sources.
    for z: Float in [3.22,7.11] {
      let shade = V3(20.018,2.515,z)
      box(shade+[0,0.56,0],[0.018,0.64,0.018],.metal,shadow)
      bakeryBand(shade,(0.232,0),(0.232,0.022),.metal,brass)
      bakeryBand(shade,(0.232,0.022),(0.089,0.153),.painted,enamel)
      bakeryBand(shade,(0.089,0.153),(0.049,0.163),.metal,brass)
      bakeryBand(shade,(0.049,0.163),(0.049,0.248),.metal,shadow)
      bakeryCap(shade,0.049,0.248,.metal,brass)
      bakeryBand(shade,(0.225,-0.009),(0.232,0),.lampDiffuser,[0.96,0.755,0.44])
      bakeryCap(shade,0.225,-0.009,.lampDiffuser,[0.96,0.755,0.44],down:true)
    }
  }

  private mutating func bakeryBand(
    _ center: V3, _ a: (Float,Float), _ b: (Float,Float), _ finish: Finish, _ tint: V3, sides: Int = 16
  ) {
    func point(_ i: Int, _ pair: (Float,Float)) -> V3 {
      let t = 2*Float.pi*Float(i%sides)/Float(sides)
      return center+V3(cos(t)*pair.0,pair.1,sin(t)*pair.0)
    }
    for i in 0..<sides {
      quad(point(i,a),point(i,b),point(i+1,b),point(i+1,a),finish,tint)
    }
  }

  private mutating func bakeryCap(
    _ center: V3, _ radius: Float, _ y: Float, _ finish: Finish, _ tint: V3,
    sides: Int = 16, down: Bool = false
  ) {
    let normal = V3(0,down ? -1 : 1,0)
    let origin = center+V3(0,y,0)
    func edge(_ i: Int) -> V3 {
      let t = 2*Float.pi*Float(i%sides)/Float(sides)
      return origin+V3(cos(t)*radius,0,sin(t)*radius)
    }
    for i in 0..<sides {
      for p in [origin,edge(down ? i : i+1),edge(down ? i+1 : i)] {
        batches[finish,default:[]].append(QuarterVertex(p,normal,[p.x*0.5,p.z*0.5],tint))
      }
    }
  }

  private mutating func bakeryInk(_ text: String, at center: V3, pitch: Float, color: V3) {
    let left = center.z-Float(text.count*6-1)*pitch/2
    for (index,letter) in text.enumerated() {
      for (row,bits) in (Self.alphabet[letter] ?? []).enumerated() {
        for col in 0..<5 where bits & (16 >> col) != 0 {
          let a = V3(center.x,center.y+(2.5-Float(row))*pitch,left+Float(index*6+col)*pitch)
          let right = V3(0,0,pitch)
          let up = V3(0,pitch,0)
          quad(a,a+right,a+right+up,a+up,.painted,color)
        }
      }
    }
  }
}
