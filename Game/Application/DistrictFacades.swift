import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// The fixed avenue blocks used by the Varsha drive. Leave public buildings,
  /// entrances, traffic space and the walking collision hulls unchanged.
  mutating func districtFacades(_ layout: StreetLayout) {
    guard layout.buildings.count > 25,
          let shop = layout.interiors[4], shop.bounds == Bounds([9.5,0],[22,11]) else { return }
    let cream = V3(0.82,0.70,0.47)
    let teal = V3(0.033,0.23,0.21)
    let oxide = V3(0.55,0.081,0.025)
    let iron = V3(0.034,0.043,0.047)
    // Enamel menu board on the solid pier between the existing long sign and
    // the awning. Two pipes terminate above it, inside the masonry outline.
    box([9.469,1.444,5.04],[0.068,1.38,0.73],.wood,[0.165,0.078,0.032])
    box([9.428,1.444,5.04],[0.015,1.31,0.66],.painted,teal)
    for y: Float in [1.05,1.455,1.87] {
      box([9.418,y,5.04],[0.007,0.015,0.57],.metal,cream)
    }
    for (text,y) in [("CHAI",Float(1.97)), ("MILK",1.68), ("BUN",1.25), ("TEA",0.91)] {
      enamel(text, origin:[9.411,y,5.04], axis:[0,0,1], pitch:0.021, ink:cream)
    }
    for z: Float in [4.72,5.3] {
      box([9.459,2.426,z],[0.039,0.563,0.041],.metal,iron)
      box([9.443,2.625,z],[0.061,0.048,0.079],.metal,cream)
    }

    let businesses: [(Int,String,V3)] = [
      (2,"RADIO",oxide),(16,"SILKS",teal),(17,"LASSI",[0.57,0.18,0.028]),
      (11,"HOTEL",[0.079,0.141,0.31]),(12,"MASALA",oxide)
    ]
    for (index,label,color) in businesses {
      let b = layout.buildings[index]
      let side: Float = b.upper.x < 0 ? 1 : -1
      let face = side > 0 ? b.upper.x : b.lower.x
      let width = b.upper.y-b.lower.y
      let center = (b.lower.y+b.upper.y)/2
      let bays = max(2,min(8,Int(width/2.75)))
      let bay = width/Float(bays)
      let shutter = index == 2 ? center : center - 0.42*bay
      let levels = 2 + index*7%4
      let height = Float(levels)*2.96 + 0.48
      // Stitched canvas laid over the existing shutter, with a rolled hem
      // and alternating short valances. Nothing hangs below 2.48 m.
      let half = min(width*0.32,3.48)
      let outer = face+side*0.97
      for panel in 0..<16 {
        let z = shutter-half+Float(panel)*half/8
        let end = z+half/8
        let tone = panel.isMultiple(of:2) ? color : cream
        let a = V3(face,3.025,z), d = V3(face,3.025,end)
        let b = V3(outer,2.714,z), c = V3(outer,2.714,end)
        if side < 0 { quad(a,b,c,d,.painted,tone) } else { quad(d,c,b,a,.painted,tone) }
        let drop: Float = panel.isMultiple(of:2) ? 0.184 : 0.166
        let offset = V3(0,drop,0)
        quad(b,c,c-offset,b-offset,.painted,tone*0.84)
        quad(c,b,b-offset,c-offset,.painted,tone*0.84)
      }
      box([outer,2.714,shutter],[0.049,0.045,2*half+0.09],.metal,iron)
      box([face+side*0.063,3.365,shutter],[0.144,0.66,half*1.92],.painted,color)
      for y: Float in [3.08,3.65] {
        box([face+side*0.14,y,shutter],[0.018,0.026,half*1.87],.painted,cream)
      }
      enamel(label,origin:[face+side*0.151,3.365,shutter],axis:[0,0,-side],pitch:0.067,ink:cream)
      // Signs on lane returns face the approaching car, clear of stair glazing.
      let x = face-side*((b.upper.x-b.lower.x)*0.58)
      let z = b.upper.y+0.058
      box([x,3.375,z],[5.96,1.444,0.136],.painted,color)
      for y: Float in [2.75,4] {
        box([x,y,z+0.074],[5.78,0.035,0.022],.painted,cream)
      }
      enamel(label,origin:[x,3.375,z+0.095],axis:[1,0,0],pitch:0.144,ink:cream)

      // Rain-water stack on the outermost pier. First-floor AC unit sits
      // on two angle brackets above the window rather than covering glass.
      let stack = b.upper.y-0.11
      box([face+side*0.062,(height+2.48)/2,stack],[0.111,height-2.48,0.11],.metal,iron)
      for level in 1...levels {
        let y = 2.96*Float(level)
        box([face+side*0.065,y,stack],[0.153,0.089,0.157],.metal,[0.29,0.30,0.28])
      }
      let unit = b.upper.y-bay/2
      let vent = face+side*0.511
      box([face+side*0.27,5.836,unit],[0.47,0.532,0.957],.painted,[0.66,0.62,0.51])
      box([vent,5.836,unit-0.091],[0.027,0.412,0.638],.metal,iron)
      for j in 0..<8 {
        box([vent+side*0.02,5.66+Float(j)*0.05,unit-0.091],[0.02,0.018,0.632],.metal,cream)
      }
      for at in [unit-0.36,unit+0.36] {
        box([face+side*0.249,5.552,at],[0.53,0.041,0.048],.metal,iron)
      }
      // Balcony with a tiled base and mixed iron and painted rails. Keep
      // the projection off the nearest lamp pole on the corner shop.
      let balcony = b.lower.y + bay
      let span = min(3.6,bay*1.56)
      box([face+side*0.373,3.79,balcony],[0.76,0.13,span],.cement,[0.47,0.39,0.27])
      for y: Float in [4.09,4.72] {
        box([face+side*0.727,y,balcony],[0.058,0.065,span],.metal,iron)
      }
      for j in 0...12 {
        let at = balcony+span*(Float(j)/12-0.5)
        box([face+side*0.727,4.287,at],[0.038,0.875,0.034],.metal,iron)
      }
      for end: Float in [-1,1] {
        box([face+side*0.358,4.26,balcony+end*(span/2-0.056)],[0.70,0.82,0.103],.plaster,color)
      }
    }

    // Insulator brackets and two slightly different cable sags per span.
    // Even the lowest wire is over five metres above the carriageway.
    for (west,east,z) in [(0,2,Float(-30)),(16,17,-49)] {
      let x0 = layout.buildings[west].upper.x+0.63
      let x1 = layout.buildings[east].lower.x-0.63
      for x in [x0,x1] {
        let side: Float = x < 0 ? -1 : 1
        box([x+side*0.313,5.796,z],[0.76,0.062,0.53],.metal,iron)
      }
      for strand in 0...1 {
        let at = z+Float(strand)*0.306-0.153
        for x in [x0,x1] {
          box([x,5.942,at],[0.096,0.23,0.093],.painted,cream)
        }
        func sample(_ i: Int) -> V3 {
          let t = Float(i)/18
          return [x0+(x1-x0)*t,6.036-(2.38+Float(strand)*0.93)*t*(1-t),at]
        }
        for j in 0..<18 {
          let a = sample(j), b = sample(j+1)
          let thickness: Float = z < -40 ? 0.092 : 0.066
          let vertical = V3(0,thickness,0), cross = V3(0,0,thickness)
          quad(a,b,b+vertical,a+vertical,.metal,iron)
          quad(a,a+cross,b+cross,b,.metal,iron)
        }
      }
    }
  }

  /// Thin surface detail on Varsha's existing road/kerb. Reuse the exact
  /// pedestrian floor for joint geometry, retain the central lane and
  /// objective markings, and keep all fittings below the visual tyre track.
  mutating func ordinaryStreetSurfaces(_ layout: StreetLayout) {
    guard layout.buildings.count > 25,
          layout.interiors[4]?.bounds == Bounds([9.5,0],[22,11]) else { return }
    func clearOfCrossings(_ lo: Float, _ hi: Float) -> Bool {
      !CityPlan.avenueCrossings.contains { $0 + 4.15 > lo && $0 - 4.15 < hi }
    }
    let seam = V3(0.23,0.215,0.19)
    let roadEdge = V3(0.63,0.61,0.53)
    // Ordinary play gets the same shallow drain gratings already used in
    // the detailed district. The study's renderer owns its own submission.
    if !DistrictStudy.enabled { districtDrainage() }
    for side: Float in [-1,1] {
      for z in stride(from: -116, through: 116, by: 2) {
        let lo = Float(z) - 0.014, hi = Float(z) + 0.014
        guard clearOfCrossings(lo, hi) else { continue }
        // Expansion cuts stop at both transitions in the bevelled kerb.
        // The 6 mm offset clears overlapping outer footway quads.
        let left = min(side * 7.78, side * 9.22)
        let right = max(side * 7.78, side * 9.22)
        func at(_ x: Float, _ z: Float) -> V3 {
          [x,QuarterSession.floor(at: [x,z]) + 0.006,z]
        }
        quad(at(left,lo),at(left,hi),at(right,hi),at(right,lo),.cement,seam)
      }
      // Muted edge paint is broken before the crossing approaches and is
      // separated from the gutter, parked-car path and turquoise goal cue.
      for k in stride(from: -116, through: 108, by: 8) {
        let lo = Float(k), hi = lo + 7.72
        guard clearOfCrossings(lo, hi) else { continue }
        let x = side * 6.97
        let tone = roadEdge * (0.88 + Float(abs(k / 8) % 4) * 0.035)
        quad([x-0.051,0.04,lo],[x-0.051,0.04,hi],
             [x+0.051,0.04,hi],[x+0.051,0.04,lo],.marking,tone)
      }
      // A handful of resurfaced utility patches share the road's existing
      // metric scan. Slightly skewed edges avoid the perfectly tiled look.
      // They are planes, not holes, road obstacles or simulation inputs.
      for z: Float in [-44,-22,19,47] {
        let lo = z-0.85, hi = z+0.95
        guard clearOfCrossings(lo, hi) else { continue }
        let x = side * 3.65
        quad([x-0.66,0.0374,lo+0.16],[x-0.56,0.0374,hi],
             [x+0.58,0.0374,hi-0.12],[x+0.65,0.0374,lo],
             .asphalt,[0.067,0.074,0.074])
      }
    }
  }

  /// Use the same cut-letter alphabet as the ticket hall. Merge consecutive
  /// painted pixels along each row to avoid building a box per dot.
  private mutating func enamel(_ text: String, origin: V3, axis: V3, pitch: Float, ink: V3) {
    let left = origin - axis * (Float(text.count*6-1)*pitch/2)
    for (index, letter) in text.enumerated() {
      for (row,bits) in (Self.alphabet[letter] ?? []).enumerated() {
        var col = 0
        while col < 5 {
          if bits & (16 >> col) == 0 { col += 1; continue }
          let start = col
          while col < 5 && bits & (16 >> col) != 0 { col += 1 }
          let y = V3(0,Float(3-row)*pitch,0)
          let a = left + axis*(Float(index*6+start)*pitch)+y
          let b = left + axis*(Float(index*6+col)*pitch)+y
          let h = V3(0,pitch*0.5,0)
          quad(a-h,b-h,b+h,a+h,.painted,ink)
        }
      }
    }
  }
}
