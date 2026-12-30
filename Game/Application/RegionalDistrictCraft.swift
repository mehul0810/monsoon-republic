import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// The station footway ends at the first and last painted edges. Both
  /// meshes must agree on that opening, even where the terrain changes pitch.
  struct StationZebra: Sendable {
    let station: RegionalAtlas.Site
    let count = 11
    let halfLength: Float = 2.3
    let width: Float = 0.41

    func center(_ i: Int) -> SIMD2<Float> {
      [station.center.x+9.77+Float(i)*0.122, station.bounds.upper.y+8.31+Float(i)*0.773]
    }

    var lower: SIMD2<Float> { center(0) - [halfLength,width/2] }
    var upper: SIMD2<Float> { center(count-1) + [halfLength,width/2] }
  }

  static let stationZebra: StationZebra? = {
    guard RegionalAtlas.landscape || !RegionalAtlas.rebuilt,
          let station = RegionalAtlas.sites.first(where: { $0.kind == .station }) else { return nil }
    return StationZebra(station:station)
  }()

  /// Aprons belong to the loaded building, including the short strip of yard
  /// beyond its host cell. All raised fittings attach to an existing wall or roof.
  mutating func districtApron(_ site: RegionalAtlas.Site) {
    guard RegionalAtlas.landscape || !RegionalAtlas.rebuilt else { return }
    switch site.kind {
    case .warehouse where abs(site.center.x-1881)<49:
      freightApron(site)
    case .station:
      stationApron(site)
    default: break
    }
  }

  /// Paint and grates follow the exact walking triangles. Split long runs to
  /// follow changes in pitch without bridging from the shed to the access road.
  private mutating func yardStripe(_ from: SIMD2<Float>, _ to: SIMD2<Float>,
                                   _ width: Float, _ pigment: V3, _ finish: Finish = .marking,
                                   lift: Float = 0.019) {
    let d = to-from
    let length = simd_length(d)
    guard length > 0.01, length <= 32 else { return }
    let rim = SIMD2(-d.y,d.x)*(width*0.5/length)
    let count = Int(ceil(length))
    func vertex(_ p: SIMD2<Float>) -> V3 {
      [p.x,RegionalAtlas.meshGround(p)+lift,p.y]
    }
    var a = vertex(from-rim), b = vertex(from+rim)
    for j in 1...count {
      let p = from+d*(Float(j)/Float(count))
      let c = vertex(p+rim), e = vertex(p-rim)
      quad(a,b,c,e,finish,pigment)
      a = e
      b = c
    }
  }

  private mutating func freightApron(_ site: RegionalAtlas.Site) {
    // Only the middle cold store has a ridge ventilator, reefer lamps
    // and the high-use painted loading zone. Its neighbours use plain bays.
    let coldStore = site.center.x == 1881
    let threshold = site.bounds.lower.y
    let grade = RegionalAtlas.ground(site.center)
    let dark = V3(0.042,0.054,0.066), amber = V3(0.85,0.48,0.052)
    let chalk = V3(0.69,0.65,0.53), marine = V3(0.049,0.188,0.207)
    // Lorry bays have different loading depths, faded tyre runs and a
    // painted keep-clear herringbone between each pair of roller doors.
    for i in -1...1 {
      let x = site.center.x+10*Float(i)
      let apron = SIMD2(x,threshold)
      let length: Float = i == 0 ? 18.5 : 15
      for side: Float in [-1,1] {
        let line = apron+[side*3.1,0]
        yardStripe(line-[0,0.7],line-[0,length],0.17,amber)
        if !coldStore { continue }
        let wheel = apron+[side*1.03,0]
        for j in 0..<4 {
          let head = wheel-[0,2.5+Float(j)*3.8]
          yardStripe(head,head+[side*0.09,-3.52],0.29,dark*(1.04+0.25*Float(j)),.cement)
        }
        let corner = line-[0,length]
        // Butt the stop line against the edge of the bay, clear of
        // the tyre runs and the long yellow rail.
        yardStripe(corner-[side*0.09,0],corner-[side*1.06,0],0.19,chalk)
      }
      if !coldStore { continue }
      if i < 1 {
        for k in 0..<10 {
          let lead = apron+[3.44,-1.5-Float(k)*1.36]
          yardStripe(lead,lead+[3.12,-1.43],0.23,amber*0.89)
        }
      }
      // Protect the shutter from canopy runoff. Lamps and cable trays
      // stay clear of the hoists, with no new posts in the loading lanes.
      let top = V3(x,grade+7.57,threshold-0.37)
      box(top,[9.99,0.21,0.72],.metal,marine)
      for sign: Float in [-1,1] {
        // The yard rises towards the western jamb. Keep the whole
        // downpipe within the wall trim's 25 cm projection.
        let duct = top+[sign*4.66,-2.2,0.24]
        box(duct,[0.19,4.4,0.22],.metal,dark)
        box(duct+[0,1.86,-0.12],[0.42,0.35,0.32],.metal,dark)
        box(duct+[0,1.775,-0.306],[0.3,0.106,0.082],.lampDiffuser,[0.97,0.67,0.34])
      }
    }
    guard coldStore else { return }
    let drain = SIMD2(site.center.x,threshold-20.41)
    for side: Float in [-1,1] {
      let start = drain+[0,side*0.24]
      yardStripe(start-[15,0],start+[15,0],0.12,chalk)
    }
    yardStripe(drain-[15,0],drain+[15,0],0.32,dark,.metal)
    // A raised monitor, ventilated below a folded metal cap.
    let roof = V3(site.center.x,grade+site.height+3,site.center.y)
    box(roof,[4.21,1.62,27],.metal,dark)
    for sign: Float in [-1,1] {
      for j in -4...4 {
        // The cap falls 0.76 m over 2.63 m. Match its height at
        // the inside edge of the rib and lap the monitor base.
        box(roof+[sign*2.12,0.13,Float(j)*3],[0.1,1.91,0.16],.metal,marine)
      }
      let edge = V3(sign*2.63,0.92,0)
      let z = V3(0,0,sign*14.1)
      let peak = roof+[0,1.68,0]
      quad(peak-z,peak+z,roof+edge+z,roof+edge-z,.metal,marine)
      box(roof+edge,[0.11,0.26,28.2],.metal,amber*0.6)
    }
  }

  private mutating func stationApron(_ site: RegionalAtlas.Site) {
    let front = site.bounds.upper.y, center = site.center.x
    let grade = RegionalAtlas.ground(site.center)
    let black = V3(0.055,0.064,0.07), brass = V3(0.87,0.515,0.053)
    let ivory = V3(0.79,0.686,0.48), oxide = V3(0.41,0.098,0.048)
    // Dress the retaining face below the existing elevated ticket windows.
    for i in -5...5 {
      let x = center+Float(i)*5.6
      let face = V3(x,grade,front)
      let height = max(0.12,grade-RegionalAtlas.meshGround([x,front])+0.36)
      box(face+[0,-height/2,0.066],[5.59,height,0.142],.firedBrick,oxide)
      box(face+[0,-0.07,0.124],[5.58,0.16,0.147],.limeRender,ivory)
      for side: Float in [-1,1] {
        let end = face+[side*2.68,-height/2,0.149]
        box(end,[0.209,height,0.16],.castConcrete,ivory*0.77)
      }
      if i.isMultiple(of:2) {
        // Ventilation slots in the plinth.
        for k in -2...2 {
          let vent = face+[Float(k)*0.29,-0.434,0.149]
          box(vent,[0.173,0.29,0.016],.metal,black)
        }
      }
    }
    // Leave the signed pedestrian approach open between the two taxi ranks.
    for offset: Float in [-24,-16,-8,0,18,26] {
      let bay = SIMD2(center+offset,front)
      yardStripe(bay+[-3.3,6],bay+[3.3,6],0.18,brass)
      for side: Float in [-1,1] {
        yardStripe(bay+[side*3.3,6.1],bay+[side*3.3,11.8],0.145,ivory)
      }
      for k in 0..<6 {
        let curb = bay+[-2.7+Float(k)*1.06,5.35]
        yardStripe(curb-[0.528,0],curb+[0.528,0],0.42,k.isMultiple(of:2) ? brass : black)
      }
    }
    let zebra = StationZebra(station:site)
    let reach = SIMD2<Float>(zebra.halfLength,0)
    for i in 0..<zebra.count {
      let stripe = zebra.center(i)
      yardStripe(stripe-reach,stripe+reach,zebra.width,ivory,lift:0.039)
    }
    // Ballast shoulders run alongside the existing sleepers. Break up
    // the edge without extending onto the paved crossing or the home path.
    for i in 0..<40 {
      let x = center-40+Float(i)*2
      let z = RegionalAtlas.sangamRailZ
      let y = RegionalAtlas.meshGround([x+1,z])+0.104
      for side: Float in [-1,1] {
        let a = V3(x,y,z+side*1.54), b = a+[2,0,0]
        let tone = 1.45+Float((i*19)%11)*0.105
        let outer = z+side*(1.91+Float((i*17)%9)*0.03)
        let c = V3(x+2,RegionalAtlas.meshGround([x+2,outer])+0.016,outer)
        let d = V3(x,RegionalAtlas.meshGround([x,outer])+0.016,outer)
        if side > 0 { quad(a,d,c,b,.cement,black*tone) }
        else { quad(a,b,c,d,.cement,black*tone) }
      }
    }
  }

  /// Narrow painted refuges on the existing paved land. No new drivable
  /// road or parking collision. Only the five spans behind the market are paved.
  mutating func pierYards() {
    guard RegionalAtlas.landscape else { return }
    let white = V3(0.62,0.58,0.48), yellow = V3(0.75,0.383,0.063)
    for i in 8...12 {
      let p = RegionalFlyover.spine[i*RegionalFlyover.supportInterval]
      for side: Float in [-1,1] {
        let edge = p+[0,side*3.1]
        yardStripe(edge-[11,0],edge+[11,0],0.21,white)
        let foot = p+[side*2.14,0]
        for k in 0..<6 {
          let a = foot+[side*Float(k)*1.38,-2.8]
          // Short breaks at the apex avoid overlapping paint triangles.
          yardStripe(a,a+[1.73*side,2.58],0.38,yellow)
          yardStripe(a+[1.73*side,2.86],a+[0,5.44],0.38,yellow)
        }
      }
    }
  }

  /// The high arcade cantilevers out from the crown curtain. Each bay
  /// uses the curtain's actual footing samples so its soffit follows
  /// the stepped wall, rather than following the mean mountain slope.
  mutating func districtHillside() {
    guard RegionalAtlas.landscape else { return }
    let ring = RegionalLandmarkPlan.crown, peak = RegionalLandmarkPlan.summit
    let up = V3(0,1,0)
    let sandstone = V3(0.79,0.47,0.193), lime = V3(0.91,0.764,0.531)
    let timber = V3(0.098,0.049,0.031)
    let shades: [V3] = [[0.579,0.132,0.047],[0.131,0.277,0.254],[0.738,0.455,0.183]]
    for i in 3...5 {
      let first = peak+ring[i], last = peak+ring[i+1]
      let count = Int(ceil(simd_distance(first,last)/15))
      let step = (last-first)/Float(count)
      let along = simd_normalize(step), across = SIMD2(along.y,-along.x)
      let axis = V3(-along.x,0,-along.y), face = V3(across.x,0,across.y)
      for j in 1..<(count-1) {
        let a = first+step*Float(j), b = a+step
        let middle = (a+b)*0.5, span = across*2.45
        let samples = [a-span,a+span,b-span,b+span,middle].map { RegionalAtlas.meshGround($0) }
        guard let top = samples.max() else { continue }
        let deck = V3(middle.x,top+4.8,middle.y)
        let edge = axis*(simd_length(step)*0.5)
        let sill = deck+face*4.91
        let shade = shades[(i+j)%shades.count]
        let eave = sill+face*0.78+up*4.86
        let ridge = deck+face*2.16+up*6.33
        quad(deck-edge,sill-edge,sill+edge,deck+edge,.limeRender,sandstone)
        quad(sill-edge-up*0.48,sill+edge-up*0.48,sill+edge,sill-edge,.limeRender,lime)
        quad(ridge-edge,eave-edge,eave+edge,ridge+edge,.painted,shade)
        quad(eave-edge-up*0.22,eave+edge-up*0.22,eave+edge,eave-edge,.wood,timber)
        // Five scalloped openings over deep reveals and a carved breast wall.
        for bay in -2...2 {
          let base = sill+edge*(Float(bay)*0.4)
          let width = edge*0.2, shadow = base-face*0.64
          let ceiling = shadow+up*5.31
          quad(shadow-width,shadow+width,ceiling+width,ceiling-width,.wood,timber)
          quad(base-width,base+width,base+width+up,base-width+up,.limeRender,sandstone)
          let lintel = base+up*5.10
          for side: Float in [-1,1] {
            let corner = base+width*side
            let support = corner-face*2.76-up*2.36
            let rib = axis*0.123
            if side < 0 || bay == 2 {
              quad(support-rib,support+rib,corner+rib,corner-rib,.limeRender,sandstone)
            }
            let trim = corner+up*3.33
            let top = lintel+width*side
            let p = corner-width*side*0.14
            if side < 0 { quad(corner+up,p+up,p+up*3.33,trim,.limeRender,lime) }
            else { quad(p+up,corner+up,trim,p+up*3.33,.limeRender,lime) }
            let arc = [trim,base+width*(0.74*side)+up*4.03,
                       base+width*(0.31*side)+up*4.27,base+up*4.64]
            let strip = [top,lintel+width*(0.74*side),lintel+width*(0.31*side),lintel]
            for k in 1...3 {
              if side < 0 { quad(arc[k-1],arc[k],strip[k],strip[k-1],.limeRender,lime) }
              else { quad(arc[k],arc[k-1],strip[k-1],strip[k],.limeRender,lime) }
            }
          }
        }
      }
    }
  }
}
