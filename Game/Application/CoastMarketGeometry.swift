import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  mutating func coastMarket(_ sector: RegionalAtlas.Sector) {
    typealias Market = RegionalAtlas.CoastMarket
    let lower = sector.lower
    for (i,x) in Market.bays.enumerated() {
      let offset = SIMD2(x,Market.front)-lower
      guard offset.x >= 0, offset.y >= 0, offset.x < RegionalAtlas.sectorSize,
            offset.y < RegionalAtlas.sectorSize else { continue }
      let y = RegionalAtlas.surface([x,Market.front])
      let origin = V3(x,y,Market.front)
      let paints: [V3] = [[0.09,0.31,0.27],[0.62,0.24,0.1],[0.11,0.22,0.34],[0.68,0.47,0.18]]
      let paint = paints[i%4], trim = V3(0.84,0.73,0.52), iron = V3(0.055,0.064,0.057)
      let roof = Float(i%3)*0.55+6.8
      func part(_ center: V3,_ extent: V3,_ finish: Finish,_ tint: V3) {
        box(origin+center,extent,finish,tint)
      }
      if Market.showcase && (i == 2 || i == 3) {
        marketShop(origin, roof:roof, silk:i == 2)
        part([0,roof,-4],[10.05,0.22,8.2],.castConcrete,paint)
        part([0,roof+0.33,-0.26],[9.9,0.6,0.19],.plaster,paint)
      } else {
        part([0,roof/2-0.5,-4.1],[9.9,roof+1,7.8],.limeRender,trim*0.87)
        part([0,roof,-4],[10.05,0.22,8.2],.castConcrete,paint)
        part([0,roof+0.33,-0.26],[9.9,0.6,0.19],.plaster,paint)
        if Market.showcase { marketCrown(origin, roof:roof, index:i) }
        // Store coordinates in metres for the display behind the front glass.
        func pane(_ u: Float,_ v: Float) -> QuarterVertex {
          QuarterVertex(origin+[u,v,-0.11],[0,0,1],[u,v],[0.04,0.105,0.107])
        }
        let a = pane(-4.8,-0.18), b = pane(4.8,-0.18)
        let c = pane(4.8,2.84), d = pane(-4.8,2.84)
        batches[.window,default:[]] += [a,b,c,a,c,d]
        part([0,0.09,-0.03],[9.55,0.27,0.08],.metal,iron)
        part([0,2.14,-0.03],[9.55,0.095,0.08],.metal,iron)
        for side: Float in [-1,1] {
          part([side*0.16,1.19,-0.042],[0.042,0.56,0.16],.metal,trim)
          part([side*3.1,0.38,-0.067],[3.05,0.43,0.08],.painted,paint)
          part([side*3.1,0.62,0.015],[3.08,0.055,0.15],.wood,trim)
        }
        for j in -3...3 {
          let u = Float(j)*1.55
          part([u,1.44,-0.055],[0.095,2.88,0.11],.metal,iron)
          if abs(j)<3 {
            let drop = Float((j+4+i)%4)*0.21+0.15
            part([u,2.78-drop/2,-0.095],[1.39,drop,0.07],.painted,paint)
          }
        }
      }
      for j in -1...1 {
        let u = Float(j)*3.05
        if RegionalAtlas.landscape {
          // Each room sits behind its own metal reveal, rail and sill.
          // Centre divider and shutters remain in front of the glass.
          let center = origin+V3(u,5.2,-0.083)
          apartmentPane(center:center,outward:[0,0,1],width:2.21,height:1.77,sill:0.82,
                        bay:3.05,storey:3.1,building:100+i,floor:1,column:j+1)
          let half = V3(1.105,0.885,0)
          let rim = [V3(-half.x,-half.y,0),V3(half.x,-half.y,0),
                     V3(half.x,half.y,0),V3(-half.x,half.y,0)]
          for k in 0..<4 {
            let a = rim[k], b = rim[(k+1)%4]
            let scale = V3(1.052,1.06,1)
            let lip = V3(0,0,0.052)
            quad(center+a*scale+lip,center+b*scale+lip,center+b,center+a,.metal,iron)
          }
        } else {
          part([u,5.2,-0.12],[2.28,1.84,0.13],.window,[0.092,0.16,0.17])
        }
        part([u,5.2,-0.02],[0.092,1.85,0.04],.wood,iron)
        part([u,4.23,0.09],[2.55,0.14,0.69],.castConcrete,trim)
        if (i+j).isMultiple(of:2) {
          for k in 0..<6 {
            part([u,5.98-Float(k)*0.13,0.05],[2.36,0.08,0.15],.wood,paint)
          }
        }
      }
      // Segmented cloth awning, contrasting valance and underside fixtures.
      for j in -7...7 {
        let u = Float(j)*0.64
        let cloth = (j+i).isMultiple(of:3) ? trim : paint
        let a = origin+V3(u-0.32,3.23,-0.18), b = a+V3(0, -0.52,2.08)
        let w = V3(0.64,0,0)
        quad(a,b,b+w,a+w,.painted,cloth)
        if Market.showcase {
          // A single unculled cloth face shares the leading edge of the awning.
          let hem = b - V3(0,0.205,0)
          quad(b,hem,hem+w,b+w,.painted,cloth)
        } else {
          part([u,2.61,1.9],[0.64,0.21,0.04],.painted,cloth)
        }
      }
      part([0,3.64,-0.08],[9.65,0.7,0.22],.painted,paint*0.56)
      for side: Float in [-1,1] {
        part([side*4.8,1.6,-0.1],[0.28,3.2,0.2],.firedBrick,trim)
        part([side*2.45,2.88,0.36],[1.42,0.07,0.12],.lampDiffuser,[1,0.81,0.51])
        part([side*4.67,4.96,-0.01],[0.12,3.5,0.13],.metal,iron)
      }
      // Original five-row fascia lettering. The raised squares share the existing lamp finish.
      let glyphs: [Character:[Int]] = [
        "T":[7,2,2,2,2],"E":[7,4,6,4,7],"A":[2,5,7,5,5],"R":[6,5,6,5,5],
        "I":[7,2,2,2,7],"C":[7,4,4,4,7],"S":[7,4,7,1,7],"L":[4,4,4,4,7],
        "M":[5,7,7,5,5],"B":[6,5,6,5,6],"O":[7,5,5,5,7],"K":[5,5,6,5,5]]
      let sign = ["TEA","RICE","SILK","BOOKS","ICE","CAKES","MART","TEA"][i]
      let silk = Market.silkStudy && i == 2
      if silk { silkSign(origin) }
      if RegionalAtlas.landscape && !silk {
        // A separate enamel face, proud of the fascia. The framed textile
        // house retains its existing larger bevel and hardware.
        let center = origin + V3(0,3.64,0.052)
        func signPoint(_ u: Float, _ v: Float) -> QuarterVertex {
          QuarterVertex(center+V3((u-0.5)*5.48,(v-0.5)*0.65,0),[0,0,1],[u,v],V3(repeating:1))
        }
        let a = signPoint(0,0), b = signPoint(1,0), c = signPoint(1,1), d = signPoint(0,1)
        batches[.silkFascia,default:[]] += [a,b,c,a,c,d]
      }
      for (j,letter) in sign.enumerated() where !silk && !RegionalAtlas.landscape {
        let u = (Float(j)-Float(sign.count-1)*0.5)*0.46
        for (row,bits) in (glyphs[letter] ?? []).enumerated() {
          for col in 0...2 where bits & (4 >> col) != 0 {
            let center = V3(u+Float(col-1)*0.098,3.64+Float(2-row)*0.098,0.05)
            if Market.showcase {
              let q = origin+center+[0,0,0.02]
              let dx = V3(0.049,0,0), dy = V3(0,0.049,0)
              quad(q-dx-dy,q+dx-dy,q+dx+dy,q-dx+dy,.lampDiffuser,trim)
            } else {
              part(center,[0.098,0.098,0.04],.lampDiffuser,trim)
            }
          }
        }
      }
      if RegionalAtlas.landscape && Market.showcase {
        regionalArcadeCraft(origin, index:i, roof:roof)
      }
      marketPlanter(x,i)
      if Market.detailed {
        marketCraft(x,i)
        marketBotany(x,i)
      }
    }
  }

  private mutating func marketPlanter(_ x: Float,_ index: Int) {
    let z = RegionalAtlas.CoastMarket.planter
    let base = V3(x,RegionalAtlas.surface([x,z]),z)
    let trunk = V3(0.25,0.145,0.069)
    box(base+[0,0.12,0],[4.2,0.59,1.72],.castConcrete,[0.34,0.32,0.27])
    box(base+[0,0.42,0],[3.91,0.06,1.42],.cement,[0.09,0.063,0.035])
    for j in 0..<4 {
      box(base+[0,0.51,-0.76+Float(j)*0.13],[4.2,0.1,0.11],.wood,trunk*1.52)
    }
    let height = Float(index*7%5)*0.62+4.6
    let scatter = ProgressiveScatter2D(seed: UInt64(index)+200)
    var crown = base+V3(0,height,0.2)
    if RegionalAtlas.landscape {
      // Seven shared rings replace the hidden end faces of fifteen stacked boxes.
      // Keep the foot in the planter and curve the stem toward the crown.
      let tilt = scatter.point(at: 0) - SIMD2<Float>(repeating: 0.5)
      let lean = V3(tilt.x*0.78,0,tilt.y*0.34)
      let root = base + V3(0,0.42,0.2)
      func ring(_ j: Int,_ k: Int) -> V3 {
        let t = Float(j)/6
        let center = root + V3(0,(height-0.42)*t,0) + lean*(t*t)
        let radius: Float = 0.19 - t*0.079 + (j == 0 ? 0.046 : 0)
        let angle = Float(k%8)*(.pi/4)
        return center + V3(cos(angle),0,sin(angle))*radius
      }
      for j in 0..<6 {
        for k in 0..<8 {
          let pigment = trunk*(0.67 + 0.37*scatter.point(at: UInt32(j*8+k)).x)
          quad(ring(j,k),ring(j+1,k),ring(j+1,k+1),ring(j,k+1),.wood,pigment)
        }
      }
      crown += lean
      marketPalmCrown(crown, index: index, scatter: scatter)
      return
    } else {
      for j in 0..<15 {
        let y = Float(j)*height/15
        let w = 0.36-0.008*Float(j)
        box(base+[0,y+height/30,0.2],[w,height/15,w],.wood,trunk*(j%2==0 ? 1 : 0.78))
      }
    }
    for j in 0..<18 {
      let a = Float(j)*2.4+Float(index)
      let ray = V3(cos(a),0,sin(a)), side = V3(-ray.z,0,ray.x)
      let reach = 2.4+Float(j%4)*0.34
      let tint = V3(0.077,0.23,0.049)*(0.74+Float(j%6)*0.105)
      func at(_ t: Float) -> V3 {
        let lift = (2.9-Float(j)*0.15)*t - 2.5*t*t
        return crown+ray*(reach*t)+V3(0,lift,0)
      }
      for k in 0..<10 {
        let t = Float(k)*0.1
        let p = at(t), q = at(t+0.1)
        for sign: Float in [-1,1] {
          let blade = side*(sign*(0.09+0.38*sin(.pi*t)))+ray*0.22-V3(0,0.19,0)
          // The leaf shader takes normalized rib distance and wind weight.
          let normal = simd_normalize(simd_cross(q-p,blade)) * -sign
          let edge: Float = sign < 0 ? 0 : 1
          let end = min(1,t+0.1)
          let a = QuarterVertex(p,normal,[0.5,t],tint)
          let b = QuarterVertex(q,normal,[0.5,end],tint)
          let c = QuarterVertex(q+blade*0.72,normal,[edge,end],tint)
          let d = QuarterVertex(p+blade,normal,[edge,t],tint)
          batches[.districtLeaf,default:[]] += sign < 0 ? [a,b,c,a,c,d] : [a,c,b,a,d,c]
        }
      }
    }
  }
}
