import MonsoonWorld
import simd

extension QuarterStreetscape {
  mutating func outerDistrict() {
    let tar = V3(0.095, 0.099, 0.094)
    let roads = CityPlan.ringRoads
    // Each horizontal run stops at the through carriageway. No overlapping road surfaces.
    for x in roads {
      box([x, 0.018, 0], [8, 0.036, 500], .asphalt, tar)
    }
    let lanes = (roads.map { ($0 - 4, $0 + 4) } + [(-7.9, 7.9)]).sorted { $0.0 < $1.0 }
    for z in roads + CityPlan.crossings {
      var start: Float = -250
      for lane in lanes + [(250,250)] {
        let end = lane.0
        if end > start && (roads.contains(z) || end <= -118 || start >= 118) {
          box([(start+end)/2, 0.018, z], [end-start,0.036,7], .asphalt, tar)
        }
        start = lane.1
      }
    }
    // The older quarter already has service roads at ±65 m. Continue them through
    // the new north and south blocks, leaving the ring intersections open.
    for x: Float in [-65,65] {
      for side: Float in [-1,1] {
        for (lo,hi): (Float,Float) in [(125.5,173.5),(180.5,228.5),(235.5,250)] {
          box([x,0.018,side*(lo+hi)/2],[6.2,0.036,hi-lo],.asphalt,tar)
        }
      }
    }
    cityFootwayScenery()
    for (i, lot) in CityPlan.lots.enumerated() { frontage(lot, index: i) }
    for tree in CityPlan.trees { shadeTree(tree) }
  }

  private mutating func frontage(_ lot: CityPlan.Lot, index: Int) {
    let b = lot.bounds, size = b.upper - b.lower, center = (b.lower + b.upper) / 2
    let x = center.x, z = center.y, width = size.x, depth = size.y
    let front = b.upper.y, left = b.lower.x
    let floors = lot.floors
    let industrial = lot.use == .mill || lot.use == .emergency || lot.use == .depot
    let storey: Float = industrial ? 4.8 : 3.18
    let height = Float(floors) * storey
    let pigments: [V3] = [[0.62,0.51,0.36],[0.54,0.57,0.49],[0.61,0.45,0.32],[0.54,0.51,0.46]]
    let pigment = pigments[index % pigments.count]
    let stone = V3(0.43,0.398,0.34), iron = V3(0.13,0.16,0.155)
    let finish: Finish = lot.use == .mill || lot.use == .school ? .firedBrick :
      industrial || lot.use == .civic ? .castConcrete : .limeRender
    let brick = V3(0.54,0.29,0.18)
    // Reserve the forward 1.4 m of the plot for shaded arcades, decks and eaves.
    box([x,height/2,z-0.7], [width,height,depth-1.4], finish, finish == .firedBrick ? brick : pigment)
    box([x,0.19,z], [width,0.38,depth], .castConcrete, stone)
    box([x,height+0.13,z-0.24], [width,0.26,depth-0.48], .castConcrete, stone)
    let bays = max(3, Int(width / (industrial ? 6 : 4.2)))
    let pitch = (width-1.4)/Float(bays)
    for floor in 0..<floors {
      let y = Float(floor)*storey
      for j in 0..<bays {
        let cx = left+0.7+(Float(j)+0.5)*pitch
        let garage = industrial && (lot.use != .mill || j == 1)
        let market = lot.use == .bazaar
        let opening = pitch*(garage || market ? 0.84 : 0.69)
        let sill: Float = garage || market || (j == bays/2 && floor == 0) ? 0.38 : 1.02
        let top: Float = garage ? 3.95 : market ? 2.69 : 2.64
        let shutter = garage || (market && j % 4 == 0)
        if lot.use == .flats && !(j == bays/2 && floor == 0) {
          apartmentPane(center: [cx, y+(top+sill)/2, front-1.342], outward: [0, 0, 1],
                        width: opening, height: top-sill, sill: sill, bay: pitch, storey: storey,
                        building: index + 43, floor: floor, column: j)
        } else {
          box([cx,y+(top+sill)/2,front-1.375], [opening,top-sill,0.066],
              shutter ? .metal : .window, shutter ? V3(0.24,0.30,0.29) : V3(0.17,0.27,0.27))
        }
        if shutter {
          for rib in 1..<7 {
            box([cx,y+sill+(top-sill)*Float(rib)/7,front-1.33], [opening,0.046,0.048], .metal, iron)
          }
        } else {
          box([cx,y+(top+sill)/2,front-1.30], [0.064,top-sill,0.09], .metal, iron)
          box([cx,y+top-0.38,front-1.30], [opening,0.06,0.09], .metal, iron)
          box([cx,y+top+0.105,front-1.12], [opening+0.30,0.15,0.60], .castConcrete, stone)
        }
        if lot.use == .flats && (j+floor+index)%3 != 1 {
          // Partly drawn woven blinds cut the repeated sky reflection at different heights.
          let drop = 0.32+Float((j*3+floor+index)%5)*0.14
          let blind = (j+floor)%3 == 0 ? V3(0.53,0.38,0.25) : V3(0.54,0.49,0.37)
          box([cx,y+top-drop/2,front-1.25],[opening*0.96,drop,0.028],.wood,blind)
          box([cx,y+top-drop,front-1.24],[opening*0.97,0.052,0.063],.wood,blind*0.63)
        }
        if floor == 0 && market && !shutter {
          // Timber bins and tiered stock under the arcade, scaled to a standing vendor.
          box([cx,0.80,front-0.60],[opening*0.86,0.86,0.83],.wood,[0.38,0.22,0.11])
          box([cx,1.25,front-0.60],[opening*0.91,0.09,0.92],.wood,[0.51,0.34,0.16])
          for bin in 0..<4 {
            let bx = cx+(Float(bin)-1.5)*opening*0.214
            box([bx,1.36,front-0.61],[opening*0.194,0.15,0.71],.wood,[0.31,0.18,0.09])
            let palette = [V3(0.75,0.35,0.08),V3(0.36,0.15,0.123),V3(0.33,0.40,0.16)]
            for stem in 0..<4 {
              let sx = bx+(Float(stem%2)-0.5)*0.22, sz = front-0.62+Float(stem/2)*0.24
              let r: Float = 0.135, y: Float = 1.43
              let tip = V3(sx,y+0.21+0.035*Float(stem%2),sz)
              let a = V3(sx-r,y,sz-r), b = V3(sx+r,y,sz-r)
              let c = V3(sx+r,y,sz+r), d = V3(sx-r,y,sz+r)
              let pigment = palette[(j+bin)%palette.count]
              for (l,h) in [(b,a),(c,b),(d,c),(a,d)] {
                let normal = simd_normalize(simd_cross(h-l,tip-l))
                for p in [l,h,tip] {
                  batches[.painted,default:[]].append(QuarterVertex(p,normal,[0,0],pigment))
                }
              }
            }
          }
        }
        if floor == 0 && j == bays/2 && !industrial && !market {
          // Recessed timber entrance and a fixed pull give institutional and domestic
          // fronts a human-sized threshold, independent of the glazing module.
          box([cx,1.47,front-1.28],[1.08,2.18,0.13],.wood,[0.27,0.165,0.104])
          box([cx,1.85,front-1.20],[0.71,0.79,0.033],.window,[0.25,0.30,0.26])
          box([cx+0.36,1.26,front-1.16],[0.045,0.31,0.08],.metal,[0.53,0.46,0.29])
        }
        let columnX = left+0.7+Float(j)*pitch
        if lot.use == .flats {
          box([cx,y+0.98,front-0.16],[pitch-0.06,0.082,0.085], .metal, iron)
          box([columnX,y+0.53,front-0.16],[0.12,1.06,0.12], .metal, iron)
          box([cx,y+0.37,front-0.19],[pitch-0.1,0.54,0.13], .limeRender, pigment*0.88)
        } else if !industrial {
          box([columnX,y+storey/2,front-0.27],[0.28,storey,0.39], .castConcrete, stone)
        }
      }
      if lot.use == .flats || lot.use == .civic || lot.use == .school {
        box([x,y+storey-0.10,front-0.69],[width,0.20,1.38],.castConcrete,stone)
      }
    }
    // Return elevations have real fenestration along side lanes.
    for sign: Float in [-1,1] {
      for floor in 0..<floors {
        for j in 0..<max(2,Int(depth/5)) {
          let wz = b.lower.y + (Float(j)+0.5)*(depth-1.4)/Float(max(2,Int(depth/5)))
          box([x+sign*(width/2+0.012),Float(floor)*storey+1.85,wz],
              [0.05,1.35,2.1], .window,[0.17,0.23,0.24])
        }
      }
    }
    switch lot.use {
    case .mill:
      for j in 0..<4 {
        let a = left+Float(j)*width/4, e = a+width/4
        quad([a,height+0.28,b.lower.y],[a,height+0.28,front-1.5],
             [e,height+1.95,front-1.5],[e,height+1.95,b.lower.y], .metal,[0.30,0.32,0.30])
        box([e-0.065,height+1.10,z-0.75],[0.13,1.65,depth-1.5],.window,[0.27,0.35,0.34])
      }
    case .bazaar, .depot, .recreation:
      let canopy = lot.use == .bazaar ? V3(0.49,0.245,0.15) : V3(0.23,0.36,0.33)
      quad([left,2.78,front],[b.upper.x,2.78,front],[b.upper.x,3.23,front-1.45],
           [left,3.23,front-1.45],.painted,canopy)
      box([x,2.7,front-0.06],[width,0.18,0.12],.painted,canopy)
    case .flats, .civic, .school, .emergency:
      box([x-width*0.24,height+0.97,z],[width*0.20,1.44,depth*0.29],finish,pigment*0.91)
    }
    // Flush, drained paving gives each arcade a clear pedestrian approach.
    box([x,0.018,front+1.2],[width,0.036,2.4],.cement,[0.42,0.39,0.34])
    box([x,0.023,front+2.28],[width,0.036,0.11],.metal,iron)
    let signY = industrial ? height+0.61 : storey+0.33
    let lettering = lot.name.uppercased()
    let glyphPitch: Float = 0.087
    let lineWidth = Float(lettering.count*6-1)*glyphPitch
    box([x,signY,front-0.10],[lineWidth+0.85,0.87,0.16], .painted,
        industrial ? V3(0.16,0.23,0.23) : V3(0.23,0.18,0.15))
    for sign: Float in [-1,1] {
      box([x+sign*lineWidth*0.38,signY-0.42,front-0.23],[0.07,0.86,0.07],.metal,iron)
    }
    for (i, char) in lettering.enumerated() {
      for (row, bits) in (Self.alphabet[char] ?? []).enumerated() {
        var start = 0
        while start < 5 {
          if bits & (16 >> start) == 0 { start += 1; continue }
          var end = start+1
          while end<5 && bits & (16 >> end) != 0 { end += 1 }
          let x0 = x-lineWidth/2+Float(i*6+start)*glyphPitch
          let x1 = x0+Float(end-start)*glyphPitch
          let y0 = signY+Float(3-row)*glyphPitch-glyphPitch/2
          quad([x0,y0,front],[x1,y0,front],[x1,y0+glyphPitch,front],[x0,y0+glyphPitch,front],
               .painted,[0.85,0.80,0.65])
          start = end
        }
      }
    }
    if lot.use == .recreation {
      // A flush, playable practice square and grass outfield beside the pavilion.
      let green = front+5.1
      box([x,0.012,green], [width,0.024,9], .painted,[0.20,0.30,0.16])
      box([x,0.024,green], [15,0.008,2.6], .cement,[0.48,0.39,0.25])
      for sign: Float in [-1,1] {
        box([x+sign*6.25,0.030,green],[0.07,0.008,2.5],.marking,[0.81,0.77,0.64])
      }
    }
  }
}

extension QuarterStreetscape {
  /// Small broadleaf street trees with forked limbs and overlapping asymmetric crowns.
  private mutating func shadeTree(_ tree: CityPlan.StreetTree) {
    let ground = V3(tree.center.x,0,tree.center.y)
    let bark = V3(0.25,0.21,0.15), stone = V3(0.42,0.40,0.34)
    let base = tree.bed
    wall(base,0.038,0.22,.castConcrete,stone)
    box(ground+[0,0.226,0],[1.47,0.025,1.47],.wood,[0.16,0.12,0.075])
    var state = UInt32(tree.seed)+37
    func unit() -> Float {
      state = state &* 1664525 &+ 1013904223
      return Float(state >> 8)/16777216
    }
    let fork = ground+V3(unit()*0.18,2.15+unit()*0.52,unit()*0.15)
    func ring(_ center: V3, _ radius: Float, _ i: Int) -> V3 {
      let theta = 2*Float.pi*Float(i)/7
      return center + V3(cos(theta)*radius,0,sin(theta)*radius)
    }
    func limb(_ a: V3, _ b: V3, _ low: Float, _ high: Float) {
      for i in 0..<7 {
        quad(ring(a,low,i),ring(b,high,i),ring(b,high,i+1),ring(a,low,i+1),.wood,bark)
      }
    }
    limb(ground,fork,0.19,0.11)
    let angle = unit()*6.28
    for k in 0..<6 {
      let t = angle+Float(k)*2.4
      let reach: Float = k == 5 ? 0.23 : 1.0+unit()*0.38
      let center = fork+V3(reach*cos(t),1.05+unit()*0.7+(k == 5 ? 0.85 : 0),reach*sin(t))
      limb(fork,center,0.085,0.04)
      let radius = 0.96+unit()*0.46
      let green = V3(0.16+unit()*0.04,0.28+unit()*0.06,0.12+unit()*0.03)
      // Open sprays of lanceolate leaves leave real gaps in the silhouette and the
      // shadow pass. Geometry is identical in the depth, reflection and colour passes.
      for _ in 0..<52 {
        let azimuth = unit()*2*Float.pi, elevation = unit()*2-1
        let horizontal = sqrt(max(0,1-elevation*elevation))
        let outward = V3(cos(azimuth)*horizontal,elevation*0.81,sin(azimuth)*horizontal)
        let spray = center+radius*(0.25+0.71*unit())*outward
        let tint = green*(0.61+0.43*unit()+0.18*elevation)
        for leaf in 0..<7 {
          let direction = azimuth+Float(leaf)*2.4+unit()*0.75
          let blade = V3(cos(direction),-0.26-unit()*0.38,sin(direction))
          let across = V3(-sin(direction),0,cos(direction))
          let root = spray+outward*Float(leaf)*0.042
          let length = 0.30+unit()*0.20, halfWidth = length*(0.16+unit()*0.045)
          let mid = root+length*0.47*blade
          let tip = root+blade*length-V3(0,0.044,0)
          let l = mid-across*halfWidth, r = mid+across*halfWidth
          let normal = simd_normalize(V3(blade.x*0.36,0.86,blade.z*0.36))
          for point in [root,r,tip,root,tip,l] {
            batches[.painted,default:[]].append(QuarterVertex(point,normal,[0,0],tint))
          }
        }
      }
    }
  }
}
