import AegisCore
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

  mutating func frontage(_ lot: CityPlan.Lot, index: Int) {
    let b = lot.bounds, size = b.upper - b.lower, center = (b.lower + b.upper) / 2
    let x = center.x, z = center.y, width = size.x, depth = size.y
    let front = b.upper.y, left = b.lower.x
    let floors = lot.floors
    let industrial = lot.use == .mill || lot.use == .emergency || lot.use == .depot
    let storey: Float = industrial ? 4.8 : 3.18
    let height = Float(floors) * storey
    let pigments: [V3] = [[0.63,0.49,0.31],[0.44,0.55,0.44],[0.64,0.40,0.26],[0.55,0.52,0.43]]
    let pigment = pigments[index % pigments.count]
    let stone = V3(0.43,0.398,0.34), iron = V3(0.13,0.16,0.155)
    // Lime-painted apartment spandrels vary with block ownership rather
    // than making every apartment identical bare concrete.
    let balconyColors: [V3] = [[0.52,0.30,0.17],[0.27,0.37,0.32],[0.54,0.46,0.34]]
    let balconyColor = balconyColors[index % balconyColors.count]
    let finish: Finish = lot.use == .mill || lot.use == .school ? .firedBrick :
      industrial || lot.use == .civic ? .castConcrete : .limeRender
    let brick = V3(0.54,0.29,0.18)
    // Draw walls at their exact collision bounds; door and lintel share the
    // same aperture. Upper mass and storeys retain the original footprint.
    let authoredRoom = CityInteriors.rooms[index]
    let room = authoredRoom.interior
    let patil = authoredRoom.id == PatilWindow.address
    let wallColor = finish == .firedBrick ? brick : pigment
    for panel in room.walls {
      if patil, let pieces = PatilWindow.wallPieces(for:panel,height:storey) {
        for (bounds, low, high) in pieces { wall(bounds,low,high,finish,wallColor) }
        patilWindow()
      } else {
        wall(panel,0,storey,finish,wallColor)
      }
    }
    wall(room.doorway, 2.50, storey, finish, finish == .firedBrick ? brick : pigment)
    wall(b, 0, 0.037, .cement, stone)
    wall(b, storey - 0.12, storey, .cement, stone)
    if height > storey {
      box([x,(height+storey)/2,z-0.7], [width,height-storey,depth-1.4],
          finish, finish == .firedBrick ? brick : pigment)
    }
    box([x,height+0.13,z-0.24], [width,0.26,depth-0.48], .castConcrete, stone)
    let bays = max(3, Int(width / (industrial ? 6 : 4.2)))
    let pitch = (width-1.4)/Float(bays)
    for floor in 0..<floors {
      let y = Float(floor)*storey
      for j in 0..<bays {
        let cx = left+0.7+(Float(j)+0.5)*pitch
        let facadeShift: Float = floor == 0 ? 1.4 : 0
        // The central ground-floor bay is the accessible entrance. Do not
        // draw a door slab, railing, shutter or market stock across it.
        if floor == 0 && (j == bays/2 ||
          (patil && abs(cx-PatilWindow.center.x) < pitch/2+PatilWindow.halfWidth+0.12)) { continue }
        let garage = industrial && (lot.use != .mill || j == 1)
        let market = lot.use == .bazaar
        let opening = pitch*(garage || market ? 0.84 : 0.69)
        let sill: Float = garage || market || (j == bays/2 && floor == 0) ? 0.38 : 1.02
        let top: Float = garage ? 3.95 : market ? 2.69 : 2.64
        let shutter = garage || (market && j % 4 == 0)
        if lot.use == .flats && !(j == bays/2 && floor == 0) {
          apartmentPane(center: [cx, y+(top+sill)/2, front-1.342+facadeShift], outward: [0, 0, 1],
                        width: opening, height: top-sill, sill: sill, bay: pitch, storey: storey,
                        building: index + 43, floor: floor, column: j)
        } else {
          box([cx,y+(top+sill)/2,front-1.375+facadeShift], [opening,top-sill,0.066],
              shutter ? .metal : .window, shutter ? V3(0.24,0.30,0.29) : V3(0.17,0.27,0.27))
        }
        if shutter {
          for rib in 1..<7 {
            box([cx,y+sill+(top-sill)*Float(rib)/7,front-1.33+facadeShift], [opening,0.046,0.048], .metal, iron)
          }
        } else {
          box([cx,y+(top+sill)/2,front-1.30+facadeShift], [0.064,top-sill,0.09], .metal, iron)
          box([cx,y+top-0.38,front-1.30+facadeShift], [opening,0.06,0.09], .metal, iron)
          box([cx,y+top+0.105,front-1.12+facadeShift], [opening+0.30,0.15,0.60], .castConcrete, stone)
        }
        if lot.use == .flats && (j+floor+index)%3 != 1 {
          // Partly drawn woven blinds cut the repeated sky reflection at different heights.
          let drop = 0.32+Float((j*3+floor+index)%5)*0.14
          let blind = (j+floor)%3 == 0 ? V3(0.53,0.38,0.25) : V3(0.54,0.49,0.37)
          box([cx,y+top-drop/2,front-1.25+facadeShift],[opening*0.96,drop,0.028],.wood,blind)
          box([cx,y+top-drop,front-1.24+facadeShift],[opening*0.97,0.052,0.063],.wood,blind*0.63)
        }
        let columnX = left+0.7+Float(j)*pitch
        let railShift: Float = floor == 0 ? 0.205 : 0
        if lot.use == .flats {
          box([cx,y+0.98,front-0.16+railShift],[pitch-0.06,0.082,0.085], .metal, iron)
          box([columnX,y+0.53,front-0.16+railShift],[0.12,1.06,0.12], .metal, iron)
          box([cx,y+0.37,front-0.19+railShift],[pitch-0.1,0.54,0.13], .limeRender,
              floor == 0 ? pigment*0.81 : balconyColor)
          if floor > 0 {
            // Upper balconies have a honed coping and spaced balusters
            // visible at grazing light; ground-floor access remains unchanged.
            box([cx,y+0.652,front-0.18],[pitch-0.10,0.048,0.19],.castConcrete,stone*1.14)
            for offset: Float in [-0.28,0.28] {
              box([cx+pitch*offset,y+0.81,front-0.16],[0.045,0.31,0.048],.metal,iron)
            }
          }
        } else if !industrial {
          box([columnX,y+storey/2,front-0.27+(floor == 0 ? 0.27 : 0)],[0.28,storey,0.39], .castConcrete, stone)
        }
      }
      if lot.use == .flats || lot.use == .civic || lot.use == .school {
        box([x,y+storey-0.10,front-0.69],[width,0.20,1.38],.castConcrete,stone)
        if lot.use == .flats {
          // Rain drip and contrasting narrow slab fascia make each
          // horizontal gallery's depth legible from the pavement.
          box([x,y+storey-0.12,front+0.027],[width-0.08,0.075,0.065],
              .cement,stone*0.76)
        }
      }
    }
    if lot.use == .flats {
      let drainX = left + 0.38
      box([drainX,height*0.5,front+0.041],[0.10,height,0.11],.metal,iron*1.25)
      for floor in 0..<floors {
        box([drainX,Float(floor)*storey+1.62,front+0.045],
            [0.145,0.072,0.145],.metal,iron*0.87)
      }
    }
    // Return elevations have real fenestration along side lanes.
    for sign: Float in [-1,1] {
      for floor in 0..<floors {
        for j in 0..<max(2,Int(depth/5)) {
          let wz = b.lower.y + (Float(j)+0.5)*(depth-1.4)/Float(max(2,Int(depth/5)))
          let windowY = Float(floor)*storey+1.85
          if lot.use == .flats && floor > 0 {
            // Sealed return panes receive the same room/parallax and lighting
            // data as the front apartments, anchored outside the solid wall.
            let bayWidth = (depth-1.4)/Float(max(2,Int(depth/5)))
            apartmentPane(center:[x+sign*(width/2+0.038),windowY,wz],outward:[sign,0,0],
                          width:2.1,height:1.35,sill:1.175,bay:bayWidth,storey:storey,
                          building:index+43,floor:floor,column:(sign<0 ? 100 : 200)+j,returnElevation:true)
            residentialReturnBay(wallX: x+sign*width/2, centerY: windowY,
                               centerZ: wz, sign: sign, building: index, floor: floor, bay: j)
          } else {
            box([x+sign*(width/2+0.012),windowY,wz],
                [0.05,1.35,2.1], .window,[0.17,0.23,0.24])
          }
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
      box([x,0.012,green], [width,0.024,9], .bungalowLawn,[0.82,0.92,0.77])
      box([x,0.024,green], [15,0.008,2.6], .cement,[0.48,0.39,0.25])
      for sign: Float in [-1,1] {
        box([x+sign*6.25,0.030,green],[0.07,0.008,2.5],.marking,[0.81,0.77,0.64])
      }
    }
  }
}

extension QuarterStreetscape {
  /// Small broadleaf street trees with forked limbs and overlapping asymmetric crowns.
  mutating func shadeTree(_ tree: CityPlan.StreetTree) {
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
    let up = V3(0,1,0)
    let fork = ground+V3(unit()*0.18,2.15+unit()*0.52,unit()*0.15)
    // Circular cross sections are perpendicular to each limb rather than
    // horizontal rings: even a spreading branch stays round at a grazing view.
    func limb(_ a: V3, _ b: V3, _ low: Float, _ high: Float, sides: Int = 7) {
      let axis = simd_normalize(b-a)
      let x = simd_normalize(simd_cross(axis,abs(axis.y)>0.95 ? V3(1,0,0) : up))
      let z = simd_cross(axis,x)
      func ring(_ radius: Float, _ i: Int) -> V3 {
        let theta = 2*Float.pi*Float(i)/Float(sides)
        return radius*(x*cos(theta)+z*sin(theta))
      }
      for i in 0..<sides {
        let left = ring(1,i), right = ring(1,i+1)
        let tint = bark*(0.78+0.33*Float(i%3)/2)
        quad(a+left*low,a+right*low,b+right*high,b+left*high,.wood,tint)
      }
    }
    let collar = ground+V3(fork.x-ground.x,0,fork.z-ground.z)*0.30+up*0.42
    limb(ground,collar,0.205,0.155)
    limb(collar,fork,0.155,0.11)
    let angle = unit()*2*Float.pi
    let fresh = V3(0.17,0.31,0.066), mature = V3(0.074,0.172,0.040)
    // The six lobes have wind-weighted overlapping broad leaves and twig
    // supports. 28 sprays × (3 broad × 12 + 5 folded × 6 + two twig faces × 6)
    // exactly matches the previous 2,184 canopy vertices per lobe.
    for k in 0..<6 {
      let t = angle+Float(k)*2.39996
      let reach: Float = k == 5 ? 0.23 : 1.0+unit()*0.38
      let center = fork+V3(reach*cos(t),1.05+unit()*0.7+(k == 5 ? 0.85 : 0),reach*sin(t))
      limb(fork,center,0.085,0.04)
      let radius = 0.96+unit()*0.46
      let hue = unit()
      let green = simd_mix(mature,fresh,V3(repeating:hue*0.56+0.12))
      for j in 0..<28 {
        let azimuth = t + Float(j)*2.39996 + 0.33*(unit()-0.5)
        let elevation = (Float(j)+0.5)/28*2-1
        let horizontal = sqrt(max(0,1-elevation*elevation))
        let outward = V3(cos(azimuth)*horizontal,elevation*0.77,sin(azimuth)*horizontal)
        let candidate = center+radius*(0.39+0.52*unit())*outward
        // Leave 2.1 m clear below the lowest blades, outside the solid planter.
        let spray = V3(candidate.x,max(2.47,candidate.y),candidate.z)
        // Two slim intersecting bark faces give each spray a real connection
        // to the parent branch without paying for invisible round twigs.
        let terminal = spray + outward*0.32
        let twigEnd = V3(terminal.x,max(2.47,terminal.y),terminal.z)
        let twigWidth = V3(-sin(azimuth),0,cos(azimuth))*0.012
        let twigRise = up * 0.012
        quad(center-twigWidth,twigEnd-twigWidth*0.35,twigEnd+twigWidth*0.35,center+twigWidth,.wood,bark*0.77)
        quad(center-twigRise,twigEnd-twigRise*0.35,twigEnd+twigRise*0.35,center+twigRise,.wood,bark*0.84)
        let growth = unit(), light = max(0,min(1,0.5+elevation*0.5))
        let layer = green*(0.66+0.36*light+0.19*growth)
        for leaf in 0..<8 {
          let direction = azimuth+Float(leaf)*2.39996+unit()*0.64
          let ray = V3(cos(direction),0,sin(direction))
          let across = V3(-sin(direction),0,cos(direction))
          let pitch = (unit()-0.56)*0.68 + elevation*0.10
          let blade = simd_normalize(ray+up*pitch)
          let root = spray+(twigEnd-spray)*(Float(leaf)/8)
          let length: Float = (leaf < 3 ? 0.36 : 0.31)+unit()*0.19
          let halfWidth = length*(0.24+unit()*0.075)
          let curve = (0.09+0.085*unit())*length
          let tint = simd_mix(layer,fresh,V3(repeating:0.08+growth*0.22)) * (0.72+0.44*unit())
          // A contrasting midrib derives from the living-leaf material's UVs.
          // The underside is tilted from its true leaf axis, not a common
          // up-facing normal; this avoids identical highlights across a lobe.
          let face = simd_normalize(up-ray*pitch)
          func v(_ t: Float, _ side: Float, _ width: Float) -> QuarterVertex {
            let arch = sin(Float.pi*t)*curve
            let pos = root+blade*(length*t)+up*arch+across*(side*halfWidth*width)
                     - up*(abs(side)*halfWidth*0.25)
            let n = simd_normalize(face+across*(side*0.38)+ray*(0.22*(2*t-1)))
            let shade: Float = (0.72+0.33*sin(Float.pi*t)+0.09*t)*(1-0.13*abs(side))
            return QuarterVertex(pos,n,[0.5+side*0.5,t],tint*shade)
          }
          let a = v(0,0,0), tip = v(1,0,0)
          if leaf < 3 {
            // Four triangles give the exposed, broader leaves a rounded
            // shoulder and taper; the interior folded leaves need only two.
            let l = v(0.34,-1,0.78), r = v(0.34,1,0.90)
            let ll = v(0.70,-1,0.72), rr = v(0.72,1,0.65)
            batches[.districtLeaf,default:[]] += [a,r,l, l,r,ll, r,rr,ll, ll,rr,tip]
          } else {
            let l = v(0.43,-1,1), r = v(0.52,1,0.93)
            batches[.districtLeaf,default:[]] += [a,r,tip, a,tip,l]
          }
        }
      }
    }
  }
}
