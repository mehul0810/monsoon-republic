import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Original fittings on closed regional shells. Ground-level details sit
  /// against their walls. Deep projections are above pedestrian head height.
  mutating func regionalArchitecture(_ site: RegionalAtlas.Site, streetDetail: Bool = false) {
    switch site.kind {
    case .tower, .warehouse, .station: break
    default: return
    }
    let p = site.center, h = site.height
    let half = (site.bounds.upper-site.bounds.lower)*0.5
    let origin = V3(p.x, RegionalAtlas.ground(p), p.y)
    let zinc = V3(0.29,0.34,0.35), oxide = V3(0.52,0.127,0.055)
    let cream = V3(0.77,0.68,0.48), ink = V3(0.032,0.054,0.065)
    let jade = V3(0.065,0.215,0.194)
    func part(_ position: V3, _ size: V3, _ finish: Finish, _ color: V3) {
      box(origin+position,size,finish,color)
    }
    switch site.kind {
    case .tower:
      if RegionalAtlas.landscape || streetDetail {
        coastTower(site,origin:origin, rooms:streetDetail)
        return
      }
      let trim = Int(p.x).isMultiple(of:4) ? oxide : jade
      let floors = min(16,Int(h/3.3))
      for side: Float in [-1,1] {
        for cross in [false,true] {
          let width = cross ? half.y : half.x
          let depth = cross ? half.x : half.y
          func facing(_ along: Float, _ level: Float, _ offset: Float, _ size: V3,
                      _ material: Finish, _ color: V3) {
            let d = side*(depth+offset)
            part(cross ? [d,level,along] : [along,level,d],
                 cross ? [size.z,size.y,size.x] : size,material,color)
          }
          for j in 0..<floors {
            let y = Float(j)*3.2+1.84
            // Match the south ribbon already on the stock shell.
            if cross || side < 0 {
              facing(0,y,0.02,[width*1.60,1.24,0.08],.window,[0.13,0.255,0.225])
            }
            let accent = (j+Int(p.x/58)).isMultiple(of:4)
            facing(0,y+0.76,0.37,[width*1.72,0.17,0.81],.castConcrete,accent ? trim : cream)
            // Unevenly drawn interior roller blinds behind the shade line.
            let bay = (3*j+Int(p.x)+(cross ? 2 : 0))%8
            let drop = Float(2+j%4)*0.18
            facing((Float(bay)-3.5)*width*0.2,y+0.62-drop/2,0.068,
                   [width*0.18,drop,0.02],.painted,[0.42,0.39,0.31])
          }
          for bay in -4...4 {
            let jamb = abs(bay)==4
            facing(Float(bay)*width*0.2,h/2,0.082,[jamb ? 0.30 : 0.11,h,0.19],
                   jamb ? .limeRender : .metal,jamb ? cream : zinc)
          }
        }
      }
      // Lift overrun, screened condenser bank and a service aerial.
      part([-3,h+1.97,1],[7,3.5,6],.castConcrete,[0.55,0.54,0.49])
      part([-3,h+3.86,1],[7.48,0.28,6.42],.metal,trim)
      part([-4,h+6,0],[0.16,4,0.16],.metal,zinc)
      for z: Float in [-5,0,5] {
        part([5,h+1,z],[3,1.54,3.6],.metal,zinc)
        for j in -3...3 {
          part([5,h+1+Float(j)*0.17,z+1.81],[2.6,0.084,0.09],.metal,ink)
        }
      }
    case .warehouse:
      let paint = Int(p.x).isMultiple(of:2) ? jade : oxide
      if RegionalAtlas.landscape {
        for side: Float in [-1,1] {
          frontage("vent",at:origin+V3(0,h+2.06,side*(half.y+0.26)),facing:side)
          quayBayFittings(at:origin+V3(0,0,side*half.y),side:side,paint:paint)
        }
        // Galvanised ventilator, roof louvres, gutter pipes and shutter warning bands.
        part([0,h+3.32,0],[3.1,0.92,30],.metal,ink)
        part([0,h+3.85,0],[3.5,0.16,30.4],.metal,zinc)
        for j in -4...4 {
          part([Float(j)*0.32,h+3.39,-15.05],[0.09,0.68,0.08],.metal,zinc)
        }
        for side: Float in [-1,1] {
          let z = side*(half.y+0.2)
          for x: Float in [-15.5,15.5] {
            part([x,h/2,z],[0.17,h,0.09],.metal,ink)
          }
          for x: Float in [-10,0,10] {
            part([x,0.67,z+side*0.03],[5.97,0.12,0.018],.painted,[0.81,0.49,0.035])
            part([x,4.56,z+side*0.03],[1.37,0.25,0.018],.painted,cream)
          }
        }
      }
      for side: Float in [-1,1] {
        let front = side*half.y
        // A continuous pleated metal rainscreen drawn as strips. Two
        // alternating face normals give each fold its own highlight.
        for j in 0..<128 {
          let x = -half.x + Float(j)*0.25
          let a = origin+V3(x,0,front+side*(j.isMultiple(of:2) ? 0.08 : 0.14))
          let b = origin+V3(x+0.25,0,front+side*(j.isMultiple(of:2) ? 0.14 : 0.08))
          let up = V3(0,h,0)
          if side>0 { quad(a,b,b+up,a+up,.metal,zinc) }
          else { quad(b,a,a+up,b+up,.metal,zinc) }
        }
        for x: Float in [-10,0,10] {
          part([x,2.4,front+side*0.17],[6,4.8,0.05],.painted,paint)
          if !RegionalAtlas.landscape {
            for j in 1..<12 {
              part([x,Float(j)*0.4,front+side*0.204],[6,0.045,0.025],.metal,ink)
            }
          }
          for u: Float in [-3.1,3.1] {
            part([x+u,2.52,front+side*0.16],[0.24,5.04,0.15],.metal,cream)
          }
          part([x,5.07,front+side*0.65],[7.7,0.15,1.4],.metal,paint)
          part([x,6.45,front+side*0.16],[8,1.14,0.065],.window,ink)
          for j in -3...3 {
            part([x+Float(j),6.45,front+side*0.21],[0.075,1.17,0.085],.metal,cream)
          }
          // Shallow triangular steel brackets above the roller shutters.
          for u: Float in [-3,3] {
            let a = origin+V3(x+u,4.25,front+side*0.18)
            let b = origin+V3(x+u,5,front+side*1.23)
            let dx = V3(0.07,0,0)
            quad(a-dx,a+dx,b+dx,b-dx,.metal,ink)
            quad(a+dx,a-dx,b-dx,b+dx,.metal,ink)
          }
        }
        for j in -7...7 {
          part([side*(half.x+0.054),h/2,Float(j)*2.3],[0.16,h,0.18],.metal,paint)
        }
        let ridge = origin+V3(0,h+3,0), eave = origin+V3(side*(half.x+0.32),h+0.24,0)
        let z = V3(0,0,side*(half.y+0.37))
        quad(ridge-z,ridge+z,eave+z,eave-z,.metal,paint)
        for end: Float in [-1,1] {
          let dz = V3(0,0,end*(half.y+0.25))
          let low = origin+V3(0,h+0.24,0)
          let normal = V3(0,0,end)
          let sequence = side == end ? [low,eave,ridge] : [low,ridge,eave]
          for v in sequence {
            batches[.painted,default:[]].append(QuarterVertex(v+dz,normal,[v.x,v.y],cream))
          }
        }
      }
    case .station:
      if RegionalAtlas.landscape || streetDetail {
        // Folded rain hood, turquoise fascia and clerestory over the public arcade.
        let sea = V3(0.052,0.184,0.265)
        for j in -5...5 {
          let x = Float(j)*5.6
          let z = half.y
          if j.isMultiple(of:2) { frontage("screen",at:origin+V3(x,5.99,z+0.32)) }
          stationLight(at:origin+V3(x,4.48,z),glass:ink,frame:jade)
          let a = origin+V3(x,4.03,z+0.26)
          let b = origin+V3(x,3.34,z+4.37)
          let dx = V3(2.8,0,0)
          quad(a-dx,b-dx,b+dx,a+dx,.metal,j.isMultiple(of:3) ? sea : sea*1.26)
          part([x,3.26,z+4.35],[5.60,0.26,0.14],.painted,sea)
          for side: Float in [-1,1] {
            // Suspend the canopy from either side of the central name board.
            if j == 0 || (abs(j) == 1 && Float(j)*side < 0) { continue }
            let pin = dx*(side*0.94)
            let top = a+pin+[0,1.1,0], foot = b+pin
            let w = V3(0.035,0,0)
            quad(top-w,foot-w,foot+w,top+w,.metal,ink)
            quad(top+w,foot+w,foot-w,top-w,.metal,ink)
          }
          part([x,6.38,z-0.07],[5.58,0.26,0.39],.limeRender,cream)
        }
      }
      // The existing platform canopy is cantilevered. Leave the entire
      // approach and rail-side crossing clear of freestanding supports.
      let face = half.y
      for bay in -5...5 {
        let x = Float(bay)*5.6
        let entrance = bay.isMultiple(of:3)
        if RegionalAtlas.landscape || streetDetail {
          stationBay(at:origin+V3(x,0,face),index:bay)
        } else {
          part([x,1.4,face+0.08],[4.95,2.8,0.075],.firedBrick,[0.43,0.172,0.073])
          part([x,entrance ? 1.24 : 1.69,face+0.14],[3.35,entrance ? 2.48 : 1.36,0.06],.window,ink)
        }
        for s: Float in [-1,1] {
          part([x+s*1.74,1.31,face+0.12],[0.16,2.62,0.16],.limeRender,cream)
          part([x+s*0.55,1.65,face+0.18],[0.08,1.54,0.06],.metal,jade)
        }
        part([x,2.59,face+0.10],[3.8,0.18,0.24],.limeRender,cream)
        part([x,2.93,face+2.2],[2.1,0.09,0.22],.lampDiffuser,[0.91,0.72,0.42])
        part([x,4.4,face+0.094],[0.24,2.36,0.18],.limeRender,cream)
      }
      part([0,3.10,face+4.42],[66,0.41,0.10],.painted,oxide)
      part([0,5.66,face+0.21],[66,0.23,0.48],.limeRender,cream)
      if RegionalAtlas.landscape || streetDetail {
        stationCrown(at:origin+V3(0,h+0.24,0))
        return
      }
      part([0,h+1.62,0],[6,2.8,6],.firedBrick,oxide)
      part([0,h+3.18,0],[6.9,0.34,6.9],.metal,jade)
      // Painted clock emblem on the station crown.
      for i in 0..<12 {
        let t = Float(i)*Float.pi/6
        part([sin(t)*1.13,h+1.6+cos(t)*1.13,3.06],[0.14,0.14,0.14],.painted,cream)
      }
      part([0,h+2.02,3.09],[0.09,0.93,0.09],.metal,ink)
      part([0.32,h+1.6,3.10],[0.68,0.11,0.11],.metal,ink)
    default: break
    }
  }
}
