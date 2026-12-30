import MonsoonWorld
import simd

/// A vertical face in metres. Positive depth points out of the existing shell.
/// Use panels for sealed faces so a pane or blind costs two visible triangles.
private struct Elevation {
  let anchor: V3
  let normal: V3
  var across: V3 { [normal.z,0,-normal.x] }
  func point(_ x: Float,_ y: Float,_ depth: Float) -> V3 {
    anchor + across*x + V3(0,y,0) + normal*depth
  }
}

extension QuarterStreetscape {
  private func facade(_ f: Elevation,_ x: Float,_ y: Float,_ width: Float,_ height: Float,
                      _ depth: Float) -> (V3,V3,V3,V3) {
    let a = f.point(x-width/2,y-height/2,depth)
    let b = a+f.across*width, dy = V3(0,height,0)
    return (a,b,b+dy,a+dy)
  }

  private mutating func panel(_ f: Elevation,_ x: Float,_ y: Float,_ width: Float,_ height: Float,
                              _ depth: Float,_ finish: Finish,_ tint: V3) {
    let (a,b,c,d) = facade(f,x,y,width,height,depth)
    quad(a,b,c,d,finish,tint)
  }

  /// Exposed fascia with a sloped top and shaded soffit, attached at the back.
  private mutating func hood(_ f: Elevation,_ x: Float,_ y: Float,_ width: Float,
                             _ projection: Float,_ tint: V3) {
    let (a,b,c,d) = facade(f,x,y,width,0.16,projection)
    let inset = f.normal*projection
    quad(a,b,c,d,.painted,tint)
    quad(d,c,c-inset+[0,0.18,0],d-inset+[0,0.18,0],.metal,tint*0.78)
    quad(b,a,a-inset,b-inset,.castConcrete,tint*0.64)
  }

  /// Copper and glass rooftop drums, also used for smaller water cisterns.
  private mutating func drum(_ base: V3, radius: Float, height: Float, finish: Finish, tint: V3) {
    let dy = V3(0,height,0)
    func rim(_ i: Int) -> V3 {
      let angle = Float(i%16)*(.pi/8)
      return base + V3(cos(angle),0,sin(angle))*radius
    }
    for i in 0..<16 {
      let a = rim(i), b = rim(i+1)
      quad(a,a+dy,b+dy,b,finish,tint)
      for q in [base+dy,b+dy,a+dy] {
        batches[.metal,default:[]].append(QuarterVertex(q,[0,1,0],[q.x,q.z],tint*0.63))
      }
    }
  }

  /// The eight existing plots share floor heights and doorway clearances.
  /// Alternate shaded residential bays, vertical blades and glazed setbacks.
  mutating func coastTower(_ site: RegionalAtlas.Site, origin: V3, rooms: Bool = false) {
    let lot = Int((site.center.x-1010)/58)
    let floors = min(16,Int(site.height/3.3))
    let h = site.height
    let stone = V3(0.75,0.68,0.54), ink = V3(0.046,0.074,0.084)
    let palettes: [V3] = [[0.52,0.18,0.071],[0.19,0.37,0.36],[0.64,0.57,0.45],
                          [0.056,0.22,0.29],[0.39,0.18,0.12],[0.08,0.14,0.16]]
    let trim = palettes[lot % palettes.count]
    let style = lot%3
    let glass = V3(0.093,0.205,0.232)*(0.67+Float(lot%4)*0.12)
    let normals: [V3] = [[0,0,1],[1,0,0],[0,0,-1],[-1,0,0]]
    for (face,normal) in normals.enumerated() {
      let front = normal.z == 1
      let width: Float = normal.x == 0 ? 23 : 25
      let f = Elevation(anchor:origin+normal*(normal.x == 0 ? 12.5 : 11.5),normal:normal)
      let pier: Float = lot.isMultiple(of:2) ? -1 : 1
      let step = width*0.1
      // A stairwell runs along one flank of each block. The clear slot
      // and deep jambs read across the street even on the narrowest lot.
      let core = 4.5*step*pier
      panel(f,core,h/2,step*0.98,h,0.03,.limeRender,trim)
      panel(f,core,h/2,step*0.34,h-1,0.045,.window,ink)
      for j in 0..<floors {
        let y = Float(j)*3.2+1.84
        let depth: Float = style == 1 ? 0.48 : 0.84
        let accent = (j+lot).isMultiple(of:3)
        if rooms && j > 0 {
          // Reuse the city's furnished rooms. Address each elevation separately
          // so opposite neighbours never share a mirrored pattern of lights.
          let height: Float = style == 0 ? 2.22 : 1.4
          for column in 0..<8 {
            let center = f.point((Float(column)-3.5)*step,y,0.084)
            apartmentPane(center:center, outward:normal, width:step-0.14, height:height,
                          sill:1.84-height/2, bay:step, storey:3.2, building:900+lot*4+face,
                          floor:j, column:column, returnElevation:true)
          }
        } else if !front || style == 0 {
          panel(f,0,y,8*step,style == 0 ? 2.22 : 1.4,0.084,.window,glass)
        }
        let span: Float = style == 1 ? 5.9 : 8.15
        let shift: Float = style == 1 ? ((j/3).isMultiple(of:2) ? -step : step) : 0
        hood(f,shift,y+(style == 0 ? 1.2 : 0.84),span*step,depth,accent ? trim : stone)
        for i in 0..<2 {
          let bay = (3*j+lot+i*5+(normal.x != 0 ? 1 : 0))%8
          let drop = 0.23 + Float((j+3*i+lot)%5)*0.17
          panel(f,(Float(bay)-3.5)*step,y+(style == 0 ? 1.1 : 0.61)-drop/2,
                step*0.82,drop,0.097,.painted,i == 0 ? stone*0.61 : trim*0.75)
        }
      }
      for bay in -4...4 {
        let broad = abs(bay)==4 || (style == 1 && bay.isMultiple(of:2))
        let x = Float(bay)*step
        let w: Float = broad ? 0.26 : 0.09
        let (a,b,c,d) = facade(f,x,h/2,w,h,0.18)
        quad(a,b,c,d,broad ? .castConcrete : .metal,broad ? stone : ink)
        if broad {
          let extend = normal*0.17
          quad(a,d,d-extend,a-extend,.metal,ink)
          quad(b,b-extend,c-extend,c,.metal,ink)
          if style == 1 {
            let fin = f.point(x,h/2+1.5,0.50)
            box(fin,abs(f.across)*0.16+abs(normal)*0.66+V3(0,h-2,0),.painted,trim)
          }
        }
      }
      // This hood is clear of the walkable ground around the block.
      hood(f,0,3.19,8.52*step,0.97,trim)
    }

    for i in 0..<3 {
      let level = 1+(i*(floors-2))/2
      let x = Float((lot+i)%3-1)*5.6
      frontage("balcony",at:origin+V3(x,Float(level)*3.2+0.62,12.5))
    }
    let roof = origin + V3(0,h+0.24,0)
    switch style {
    case 0:
      // Faceted sea-facing lantern with glazed clerestory and crown.
      let c = roof + V3(lot == 3 ? 3 : -3,0,2.4)
      let height: Float = 3.6 + Float(lot%5)*0.64
      drum(c,radius:7.28,height:height,finish:.window,tint:glass)
      drum(c+[0,height,0],radius:7.56,height:0.43,finish:.metal,tint:stone)
      for i in 0..<16 {
        let t = Float(i)*(.pi/8)
        box(c+[7.27*cos(t),height/2,7.27*sin(t)],[0.19,height,0.19],.metal,trim)
      }
    case 1:
      // Split the lift core into a fin and a receding penthouse.
      box(roof+[-4,2.3,-2],[9,4.6,12],.window,glass)
      box(roof+[-4,4.77,-2],[10.1,0.34,12.8],.painted,stone)
      box(roof+[1,3.45,-2],[1,6.9,11],.castConcrete,trim)
      for i in -3...3 {
        box(roof+[-4+Float(i)*1.22,2.3,4.12],[0.14,4.6,0.35],.metal,ink)
      }
    default:
      // Raised shade roof over a recessed glazed lounge and louvred plant.
      box(roof+[0,2,1],[14,4,13],.window,glass)
      for side: Float in [-1,1] {
        for j in -2...2 {
          box(roof+[Float(j)*4.2,2.22,side*8.7],[0.26,4.44,0.26],.castConcrete,stone)
        }
      }
      box(roof+[0,4.66,0],[20,0.44,19],.painted,trim)
    }
    let service = roof + V3(6,0,-9)
    box(service+[0,1.15,0],[5,2.3,4.2],.metal,ink)
    for i in 0..<6 {
      box(service+[0,0.24+Float(i)*0.34,2.16],[4.7,0.12,0.18],.metal,stone)
    }
    box(service+[-1,4.86,0],[0.14,5.12,0.14],.metal,ink)
  }
}

extension QuarterStreetscape {
  // Local metres for the recessed window return. Only the station uses
  // tagged glass. Other windows keep the existing world-space coordinates.
  private mutating func stationPane(_ face: Elevation, center: Float, width: Float,
                                    height: Float, depth: Float, glass: V3, tag: Float) {
    let x = width / 2
    let corners: [SIMD2<Float>] = [[-x,0],[x,0],[x,height],[-x,height]]
    for i in [0,1,2,0,2,3] {
      let uv = corners[i]
      let p = face.point(uv.x,center-height/2+uv.y,depth)
      var vertex = QuarterVertex(p,face.normal,uv,glass)
      vertex.tint.w = tag
      batches[.window,default:[]].append(vertex)
    }
  }

  mutating func stationLight(at origin: V3, glass: V3, frame: V3) {
    let front = Elevation(anchor:origin,normal:[0,0,1])
    stationPane(front,center:0,width:5.26,height:1.98,depth:0.12,glass:glass,tag:2)
    for k in -2...2 {
      panel(front,Float(k)*1.04,0,0.062,1.91,0.2,.metal,frame)
    }
    panel(front,0,-0.11,5.28,0.085,0.24,.metal,frame)
  }

  mutating func stationCrown(at base: V3) {
    let enamel = V3(0.049,0.185,0.26), zinc = V3(0.31,0.39,0.41)
    let cream = V3(0.93,0.76,0.42), black = V3(0.035,0.045,0.051)
    // Paired arched train shed roofs under transverse ribs. Their exposed
    // fanlights meet the existing station wall behind the rain canopy.
    for side: Float in [-1,1] {
      let origin = base + V3(side*18.3,0,0)
      func arch(_ i: Int,_ z: Float) -> V3 {
        let angle = Float(i)*(.pi/12)
        return origin + V3(-13.85*cos(angle),3.6*sin(angle),z)
      }
      for i in 0..<12 {
        quad(arch(i,-7.5),arch(i,7.5),arch(i+1,7.5),arch(i+1,-7.5),.metal,
             i.isMultiple(of:3) ? enamel : enamel*1.43)
        let rise = V3(0,0.027,0)
        for z: Float in [-7.41,-3.7,0,3.7,7.41] {
          quad(arch(i,z-0.083)+rise,arch(i,z+0.083)+rise,
               arch(i+1,z+0.083)+rise,arch(i+1,z-0.083)+rise,.metal,zinc)
        }
        for end: Float in [-1,1] {
          let z = end*7.5
          let a = arch(i,z), b = arch(i+1,z)
          for q in [origin+V3(0,0,z),end>0 ? b : a,end>0 ? a : b] {
            batches[.window,default:[]].append(QuarterVertex(q,[0,0,end],[q.x,q.y],black))
          }
          let pin = V3(end*0.063,0,0)
          let start = origin+V3(0,0,z+end*0.04)
          let stop = a+V3(0,0,end*0.04)
          if i > 0 { quad(start-pin,start+pin,stop+pin,stop-pin,.metal,zinc) }
        }
      }
    }
    // A broad clock tower aligned with the middle entrance.
    box(base+[0,3,2.8],[8.9,6,9.3],.firedBrick,[0.57,0.24,0.096])
    box(base+[0,6.2,2.8],[9.68,0.4,9.9],.castConcrete,cream)
    box(base+[0,6.98,2.8],[6.28,1.16,7.48],.metal,enamel)
    let dial = base+V3(0,3.08,7.47)
    for i in 0..<24 {
      func tick(_ k: Int) -> V3 {
        let t = Float(k%24)*(.pi/12)
        return V3(cos(t),sin(t),0)
      }
      let a = tick(i), b = tick(i+1)
      quad(dial+a*1.68,dial+a*1.94,dial+b*1.94,dial+b*1.68,.metal,black)
      for q in [dial,dial+a*1.68,dial+b*1.68] {
        batches[.painted,default:[]].append(QuarterVertex(q,[0,0,1],[q.x,q.y],cream))
      }
      if i.isMultiple(of:2) {
        panel(Elevation(anchor:dial,normal:[0,0,1]),a.x*1.42,a.y*1.42,0.14,0.14,0.04,.painted,black)
      }
    }
    box(dial+[0,0.62,0.067],[0.106,1.34,0.066],.painted,black)
    box(dial+[0.445,0,0.085],[1,0.11,0.064],.painted,black)
  }

  /// Embellish only the existing wall and roof surfaces. The full-width clear
  /// threshold and ramp on the X-facing entrance keep their surveyed extents.
  mutating func regionalRoofscape(_ site: RegionalAtlas.Site, home: RegionalHomes.Home) {
    guard site.kind == .courtyard else { return }
    let p = site.center
    let half = (site.bounds.upper-site.bounds.lower)*0.5
    let h = site.height
    let center = V3(p.x,home.floorY,p.y)
    let roof = center+V3(0,h+0.24,0)
    let heritage = p.x < 0
    let phase = home.siteIndex
    let stucco: [V3] = [[0.78,0.48,0.24],[0.77,0.62,0.44],[0.593,0.29,0.153],[0.64,0.66,0.54]]
    let pigment = stucco[phase%stucco.count]
    let timber = V3(0.18,0.089,0.047), trim = V3(0.83,0.69,0.43)
    for normal: V3 in [[0,0,1],[0,0,-1],[-1,0,0],[1,0,0]] {
      let wide = normal.z != 0
      let face = Elevation(anchor:center+normal*(wide ? half.y : half.x),normal:normal)
      let width: Float = (wide ? half.x : half.y)*2
      let bays = heritage && wide ? 7 : 5
      let step = width/Float(bays)
      let height: Float = heritage ? 4.92 : 4.57
      let front = normal.x == (home.interior.facingNegativeX ? -1 : 1)
      panel(face,0,(h+3)/2,width,h-3,0.075,.limeRender,pigment)
      hood(face,0,3.09,width,heritage ? 0.59 : 0.47,pigment)
      for i in 0..<bays {
        let x = Float(i-bays/2)*step
        // The threshold itself receives only the weather hood above it.
        if !front || i != bays/2 {
          if normal.z != 1 { panel(face,x,1.68,step*0.58,1.44,0.074,.window,timber) }
          panel(face,x,1.71,0.11,1.49,0.098,.wood,timber)
        }
        if heritage {
          archOpening(on:face,x:x,y:height,width:step*0.61,trim:trim)
          if (phase+i).isMultiple(of:3) {
            hood(face,x,5.99,step*0.91,0.87,trim)
            box(face.point(x,4.0,0.32),abs(face.across)*(step*0.8)+abs(normal)*0.69+[0,0.17,0],
                .castConcrete,pigment)
            for k in -3...3 {
              let column = face.point(x+Float(k)*step*0.12,4.34,0.62)
              box(column,[0.069,0.65,0.069],.limeRender,trim)
            }
            panel(face,x,4.69,step*0.79,0.097,0.68,.wood,timber)
          }
        } else {
          panel(face,x,height,step*0.64,1.57,0.10,.window,[0.11,0.23,0.21])
          panel(face,x,height,0.09,1.59,0.12,.painted,trim)
          hood(face,x,5.48,step*0.85,0.66,(phase+i).isMultiple(of:2) ? timber : pigment)
        }
      }
    }
    if heritage {
      let edge = V3(0,0,half.y-0.22)
      for side: Float in [-1,1] {
        box(roof+edge*side+[0,0.4,0],[half.x*2,0.8,0.47],.limeRender,pigment)
        box(roof+[side*(half.x-0.22),0.4,0],[0.44,0.8,half.y*2-0.91],.limeRender,pigment)
      }
      let side: Float = phase.isMultiple(of:2) ? -1 : 1
      hillPavilion(roof+V3(side*7,0,3),scale:0.38+Float(phase%3)*0.074)
      box(roof+[-side*6,1.19,-1],[6,2.38,6.4],.limeRender,pigment)
      box(roof+[-side*6,2.49,-1],[6.51,0.22,6.94],.castConcrete,trim)
    } else {
      let side: Float = phase.isMultiple(of:2) ? -1 : 1
      let rise = Float(phase%4)*0.82+1.96
      box(roof+[side*3,rise/2,-2],[6,rise,6],.limeRender,pigment)
      box(roof+[side*3,rise+0.12,-2],[6.48,0.24,6.48],.metal,timber)
      drum(roof+[-side*4,0,3.2],radius:1.36,height:2.68,finish:.metal,tint:[0.088,0.132,0.144])
    }
  }

  private mutating func archOpening(on f: Elevation,x: Float,y: Float,width: Float,trim: V3) {
    let inset = V3(0.074,0.045,0.029)
    panel(f,x,y-0.42,width,1.34,0.11,.wood,inset)
    for sign: Float in [-1,1] {
      panel(f,x+sign*(width/2+0.083),y-0.42,0.166,1.47,0.14,.limeRender,trim)
    }
    let hub = f.point(x,y+0.248,0.11)
    func point(_ i: Int,_ scale: Float) -> V3 {
      let angle = Float(i)*(.pi/12)
      let r = scale*(i.isMultiple(of:2) ? 0.92 : 1)
      return hub+f.across*(width*0.5*r*cos(angle))+V3(0,0.84*r*sin(angle),0)
    }
    for k in 0..<12 {
      let a = point(k,1), b = point(k+1,1)
      for q in [hub,a,b] {
        batches[.wood,default:[]].append(QuarterVertex(q,f.normal,[simd_dot(q,f.across),q.y],inset))
      }
      quad(a,point(k,1.22),point(k+1,1.22),b,.limeRender,trim)
    }
  }
}

extension QuarterStreetscape {
  /// Cut the same enamel alphabet as the ticket hall into flat horizontal
  /// strips. Fuse touching pixels within a row, keeping the sign inexpensive.
  private mutating func enamel(_ title: String, face: Elevation, y: Float, depth: Float,
                               pitch: Float, color: V3) {
    let midpoint = Float(6*title.count-1)*0.5
    for (index,letter) in title.enumerated() {
      for (line,bits) in (Self.alphabet[letter] ?? []).enumerated() {
        var start = 0
        for k in 0...5 where (bits & (16 >> k)) == 0 {
          if k > start {
            let x = (Float(index*6)+Float(start+k)*0.5-midpoint)*pitch
            panel(face,x,y+Float(3-line)*pitch,Float(k-start)*pitch,pitch,depth,.painted,color)
          }
          start = k+1
        }
      }
    }
  }

  mutating func stationBay(at origin: V3, index: Int) {
    let f = Elevation(anchor:origin,normal:[0,0,1])
    let yellow = V3(0.98,0.65,0.087), blue = V3(0.025,0.083,0.128)
    let paper = V3(0.92,0.84,0.63), teak = V3(0.24,0.086,0.044)
    let entrance = index.isMultiple(of:3)
    panel(f,0,1.4,5.51,2.8,0.118,.firedBrick,[0.52,0.191,0.071])
    stationPane(f,center:entrance ? 1.24 : 1.69,width:3.35,height:entrance ? 2.48 : 1.36,
                depth:0.17,glass:blue,tag:entrance ? 4 : 3)
    // Teak kick rail, ticket ledge and wall-mounted timetables.
    panel(f,0,entrance ? 0.26 : 0.83,3.32,0.33,0.195,.wood,teak)
    if !entrance {
      box(f.point(0,1,0.16),[3.48,0.1,0.17],.limeRender,paper)
      let x: Float = index.isMultiple(of:2) ? 2.17 : -2.17
      panel(f,x,1.68,0.67,1.28,0.152,.painted,blue)
      panel(f,x,2.13,0.55,0.18,0.17,.painted,yellow)
      for j in 0..<6 {
        let width: Float = (index+j).isMultiple(of:3) ? 0.32 : 0.48
        panel(f,x-0.24+width*0.5,1.92-Float(j)*0.133,width,0.055,0.17,.painted,paper)
      }
    } else {
      for side: Float in [-1,1] {
        panel(f,side*0.14,1.22,0.072,0.65,0.212,.metal,paper)
      }
    }
    // Individual green and cream valances stay above the pedestrian route.
    panel(f,0,3.11,5.54,0.31,4.476,.painted,index.isMultiple(of:2) ? blue : tealEnamel)
    panel(f,0,2.97,5.54,0.05,4.489,.painted,yellow)
    if index == 0 {
      // Leave enough depth between backing, enamel and lettering for the
      // oblique approach. A 25 mm inset lost the last letter to the backing.
      box(f.point(0,5.07,0.48),[9.95,2.28,0.22],.metal,blue)
      panel(f,0,5.07,9.19,1.88,0.75,.painted,yellow)
      enamel("SANGAM",face:f,y:5.07,depth:0.94,pitch:0.217,color:blue)
    }
  }

  private var tealEnamel: V3 { [0.037,0.27,0.27] }

  /// Sheet-metal shutter ribs, bay stencils and high-contrast post guards.
  /// The visible plane of every fitting stays inside the jamb projection.
  mutating func quayBayFittings(at origin: V3, side: Float, paint: V3) {
    let f = Elevation(anchor:origin,normal:[0,0,side])
    let ink = V3(0.032,0.042,0.051), gold = V3(0.99,0.58,0.044)
    let ivory = V3(0.91,0.84,0.65)
    panel(f,0,8.93,8.4,1.23,0.30,.painted,tealEnamel*0.42)
    enamel("SAGAR",face:f,y:8.93,depth:0.334,pitch:0.143,color:ivory)
    for i in 0..<3 {
      let x = Float(i-1)*10
      for j in 1..<12 {
        panel(f,x,Float(j)*0.4,6,0.052,0.212,.metal,ink)
      }
      panel(f,x,3.22,1.72,1.98,0.224,.painted,ink)
      // Seven-segment numerals, one per shutter, large enough from the yard.
      let segments: [[Int]] = [[1,2],[0,1,6,4,3],[0,1,6,2,3]]
      for segment in segments[i] {
        let horizontal = segment.isMultiple(of:3)
        let left = segment == 4 || segment == 5
        let top = segment == 1 || segment == 5
        let dx: Float = horizontal ? 0 : ((left || i == 0) ? (i == 0 ? 0 : -0.43) : 0.43)
        let dy: Float = horizontal ? (segment == 0 ? 0.74 : (segment == 3 ? -0.74 : 0)) : (top ? 0.37 : -0.37)
        panel(f,x+dx,3.22+dy,horizontal ? 0.98 : 0.18,horizontal ? 0.18 : 0.57,0.241,.painted,ivory)
      }
      panel(f,x,5.07,7.66,0.13,1.368,.painted,gold)
      for sign: Float in [-1,1] {
        let post = x+sign*3.13
        panel(f,post,1.56,0.56,3.12,0.239,.painted,ink)
        for k in 0..<5 {
          let a = f.point(post-0.279,0.25+Float(k)*0.556,0.248)
          let b = a + f.across*0.558 + V3(0,sign*0.23,0)
          let up = V3(0,0.257,0)
          quad(a,b,b+up,a+up,.painted,gold)
        }
        let plate = x+sign*3.69
        panel(f,plate,4.26,0.95,0.72,0.186,.painted,paint)
        panel(f,plate,4.26,0.76,0.53,0.211,.metal,ivory)
      }
    }
  }
}
