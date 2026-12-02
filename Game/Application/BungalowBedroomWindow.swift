import AegisCore
import simd

extension QuarterStreetscape {
  /// The bedroom retains a solid sill and window collision. Its view is into
  /// the actual side garden, with the same plants visible from the garden path.
  mutating func bedroomWindow(in wallBounds: Bounds) {
    let low: Float = 3.90, high: Float = 7.15
    let middle = (low+high)/2
    let sill: Float = 0.69, head: Float = 2.77
    let paint: V3 = [0.78,0.75,0.68], iron: V3 = [0.054,0.053,0.048]
    let cut = Bounds([41,low],[41.2,high])
    wall(Bounds(wallBounds.lower,[41.2,low]),0.04,3,.plaster,paint)
    wall(Bounds([41,high],wallBounds.upper),0.04,3,.plaster,paint)
    wall(cut,0.04,sill,.plaster,paint)
    wall(cut,head,3,.plaster,paint)
    for z in [low,(low+high)/2,high] {
      box([41.11,(sill+head)/2,z],[0.12,head-sill,0.065],.metal,iron)
    }
    for y in [sill,head] {
      box([41.11,y,middle],[0.16,0.067,high-low+0.065],.metal,iron)
    }
    box([41.19,sill-0.034,middle],[0.23,0.057,high-low+0.14],.wood,[0.40,0.31,0.21])
    quad([41.10,sill,low],[41.10,head,low],[41.10,head,high],[41.10,sill,high],
         .displayGlass,[0.90,0.94,0.93])
    box([41.36,2.94,middle],[0.055,0.044,4.25],.metal,iron)
    for side: Float in [-1,1] {
      // The pleat spacing increases and drifts subtly toward a weighted hem.
      func drape(_ u: Float,_ v: Float) -> V3 {
        let phase = u*7*2*Float.pi + 0.32*sin(v*2.7+u*3.1)
        let x = 41.38 + 0.057*cos(phase) + 0.018*(1-v)*sin(phase*0.46)
        let y = 0.092 + v*2.83 + (1-v)*0.018*sin(phase)
        return [x,y,middle + side*(1.34+u*(0.64-0.06*v))]
      }
      for i in 0..<56 { for j in 0..<5 {
        let u=Float(i)/56, v=Float(j)/5
        let a=drape(u,v), b=drape(Float(i+1)/56,v)
        let c=drape(Float(i+1)/56,Float(j+1)/5), d=drape(u,Float(j+1)/5)
        if side < 0 { quad(a,b,c,d,.bedroomCurtain,[0.88,0.84,0.73]) }
        else { quad(d,c,b,a,.bedroomCurtain,[0.88,0.84,0.73]) }
      }}
    }
    // Skirting and an original framed relief on the headboard wall.
    box([41.218,0.113,4],[0.034,0.101,7.78],.wood,[0.43,0.30,0.18])
    box([44.95,0.113,7.775],[7.50,0.101,0.045],.wood,[0.43,0.30,0.18])
    box([44.00,2.16,7.766],[0.88,0.95,0.042],.metal,[0.22,0.16,0.09])
    let origin = V3(44,2.16,7.737)
    let corners: [(V3,SIMD2<Float>)] = [(V3(-0.418,0.452,0),SIMD2<Float>(0,0)),(V3(0.418,0.452,0),[1,0]),
                    (V3(0.418,-0.452,0),[1,1]),(V3(-0.418,-0.452,0),[0,1])]
    let vertices = corners.map {
      QuarterVertex(origin+$0.0,[0,0,-1],$0.1,[1,1,1])
    }
    for i in [0,1,2,0,2,3] { batches[.bedroomPrint,default:[]].append(vertices[i]) }
  }
}
