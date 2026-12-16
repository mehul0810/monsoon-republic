import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Bedrock ribs and their broken tails around the upper river's 12 m drop.
  /// Each outcrop is X, Z and long radius in metres. Keep breaks between
  /// ribs where the current passes and two irregular shoals along the banks.
  mutating func riverStones() {
    guard RegionalAtlas.landscape else { return }
    let outcrops: [V3] = [
      [-272,-2322,4], [-155,-2304,5], [-300,-2290,6], [-214,-2290,3],
      [-322,-2283,5], [-260,-2283,7], [-184,-2277,4], [-294,-2272,4],
      [-334,-2272,6], [-276,-2266,7], [-218,-2266,5], [-198,-2261,3],
      [-346,-2261,6], [-318,-2254,7], [-304,-2254,4], [-235,-2254,6],
      [-365,-2249,5], [-265,-2249,5], [-248,-2241,3], [-376,-2241,4],
      [-341,-2235,5], [-392,-2228,6], [-239,-2228,4], [-263,-2215,6],
      [-432,-2204,5]
    ]
    // At most 25 × (108 + 4 × 60) = 8,700 static vertices. The stones
    // stay in impassable water. No new obstacle or stream owner is needed.
    for (i,rib) in outcrops.enumerated() {
      let center = SIMD2(rib.x,rib.y)
      let noise = ProgressiveScatter2D(seed:0x51d74 + UInt64(i))
      let tilt = noise.point(at:0)
      let bearing: Float = 0.42 + tilt.y*0.86
      let shale = V3(0.146,0.151,0.143) + V3(0.15,0.082,0.035)*tilt.x
      for j in 0...4 {
        let group = noise.point(at:UInt32(j+1))
        let angle = bearing + Float(j)*2.39996 + group.x*0.47
        let size: Float = j < 3 ? 0.34+group.y*0.27 : 0.11+group.y*0.14
        let radius = j == 0 ? rib.z : rib.z*size
        let reach: Float = j == 0 ? 0 : rib.z*(0.83+group.y*0.74)
        let place = center + SIMD2(cos(angle),sin(angle))*reach
        let bed = RegionalAtlas.meshGround(place)
        let level = RegionalAtlas.waterLevel(place)
        guard RegionalAtlas.bank(place) < -radius*1.35,
              RegionalAtlas.carriageway(place).distance > radius+12, bed < level else { continue }
        let foot = min(bed,RegionalCanopy.backdropHeight(place))-0.23
        riverStone(place,base:foot,level:level,radius:radius,azimuth:bearing+group.x-0.5,
                   shade:shale*(0.72+0.62*group.x),large:j==0,
                   noise:noise,key:UInt32(10+j*10))
      }
    }
  }

  private mutating func riverStone(_ p: SIMD2<Float>,base: Float,level: Float,radius: Float,
                                   azimuth: Float,shade: V3,large: Bool,
                                   noise: ProgressiveScatter2D,key: UInt32) {
    let shape = noise.point(at:key)
    let count = large ? 6 : 5
    let axis = SIMD2(cos(azimuth),sin(azimuth))
    let side = SIMD2(-axis.y,axis.x)*(0.48+0.43*shape.x)
    let height = radius * (0.31+0.37*shape.y)
    let tip = p + axis*((shape.x-0.5)*radius*0.36)
    let peak = V3(tip.x,level+height,tip.y)
    let floor = V3(p.x,base,p.y)
    func ring(_ index: Int) -> (foot: V3, lip: V3, shoulder: V3) {
      let seed = noise.point(at:key+UInt32(index+1))
      let angle = (Float(index)+seed.x*0.34)*2*Float.pi/Float(count)
      let ray = (axis*cos(angle) + side*sin(angle)) * (radius*(0.74+0.26*seed.y))
      let low = p+ray*0.87, outer = p+ray
      let edge = p+ray*(0.43+0.36*seed.x)
      let crest = level+height*(0.52+0.31*seed.y+0.11*cos(angle))
      return (V3(low.x,base,low.y),V3(outer.x,level+height*seed.x*0.24,outer.y),
              V3(edge.x,crest,edge.y))
    }
    func triangle(_ a: V3,_ b: V3,_ c: V3) -> [QuarterVertex] {
      let n = simd_normalize(simd_cross(b-a,c-a))
      return [a,b,c].map { v in
        let q = SIMD2(v.x,v.z)
        let dry = simd_smoothstep(0.02,0.56,v.y-RegionalAtlas.waterLevel(q))
        let surface = shade*(0.39+0.72*dry)
        return QuarterVertex(v,n,q+SIMD2(-0.67,0.95)*v.y,surface)
      }
    }
    var a = ring(0)
    for k in 1...count {
      let b = ring(k%count)
      let l = large ? a.lip : a.shoulder, r = large ? b.lip : b.shoulder
      batches[.cement,default:[]] += triangle(floor,a.foot,b.foot)
      batches[.cement,default:[]] += triangle(a.foot,l,r)
      batches[.cement,default:[]] += triangle(a.foot,r,b.foot)
      if large {
        batches[.cement,default:[]] += triangle(l,a.shoulder,b.shoulder)
        batches[.cement,default:[]] += triangle(l,b.shoulder,r)
      }
      batches[.cement,default:[]] += triangle(a.shoulder,peak,b.shoulder)
      a = b
    }
  }
}
