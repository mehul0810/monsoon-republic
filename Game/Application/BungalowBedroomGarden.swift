import MonsoonWorld
import simd

extension QuarterStreetscape {
  mutating func bedroomGarden() {
    let bed = KavyaBungalow.sideGarden
    wall(bed,0.03,0.19,.cement,[0.34,0.30,0.24])
    box([36.33,0.194,4.6],[2.23,0.012,10.28],.painted,[0.13,0.095,0.055])
    box([35.23,1.30,4.6],[0.15,2.24,10.35],.plaster,[0.51,0.56,0.43])
    var seed: UInt32 = 1987
    func random() -> Float {
      seed = seed &* 1664525 &+ 1013904223
      return Float(seed >> 8)/16777216
    }
    func stem(_ a: V3, _ b: V3, _ r0: Float, _ r1: Float) {
      let axis = simd_normalize(b-a)
      let u = simd_normalize(simd_cross(axis,abs(axis.y)>0.85 ? V3(1,0,0) : V3(0,1,0)))
      let v = simd_cross(axis,u)
      for t in 0..<7 {
        let k = Float(t)*2*Float.pi/7, next = Float(t+1)*2*Float.pi/7
        let s = u*cos(k)+v*sin(k), e = u*cos(next)+v*sin(next)
        quad(a+r0*s,a+r0*e,b+r1*e,b+r1*s,.wood,[0.21,0.17,0.115])
      }
    }
    func spray(_ center: V3, _ size: Float, _ yaw: Float) {
      // Crossed boughs are anchored to the tree in world space. Each leaf
      // cluster has its own orientation; the canopy never turns with the camera.
      let side = V3(sin(yaw),0,cos(yaw))*size
      let up = V3(0.08,size*0.66,0)
      let normal = simd_normalize(simd_cross(side,up))
      let tint = V3(repeating:0.84+random()*0.28)
      let vertices = [(center-side-up,SIMD2<Float>(0,1)),(center+side-up,[1,1]),
                      (center+side+up,[1,0]),(center-side+up,[0,0])].map {
        QuarterVertex($0.0,normal,$0.1,tint)
      }
      for i in [0,1,2,0,2,3] { batches[.gardenSpray,default:[]].append(vertices[i]) }
    }
    for (index,z): (Int,Float) in [0.3,3.48,7.43,9.12].enumerated() {
      let base = V3(36.25+random()*0.37,0.19,z)
      let fork = base + V3(0.17,1.20+random()*0.50,0.16)
      stem(base,fork,0.105,0.077)
      for limb in 0..<6 {
        let angle = Float(limb)*2.4+Float(index)
        let elbow = fork + V3(cos(angle)*0.52,0.71+random()*0.48,sin(angle)*0.52)
        stem(fork,elbow,0.063,0.039)
        for _ in 0..<4 {
          let theta = angle+random()*1.9-0.95
          let tip = elbow+V3(cos(theta)*(0.55+random()),0.26+random()*0.86,sin(theta)*(0.65+random()))
          stem(elbow,tip,0.032,0.012)
          for _ in 0..<3 {
            spray(tip+V3(random()-0.5,random()*0.39,random()-0.5),0.63+random()*0.53,random()*Float.pi)
          }
        }
      }
    }
    // Cupped lanceolate leaves emerge on stalks at different heights under
    // the canopy. The raised midrib and drooping tip are geometry at close range.
    for i in 0..<26 {
      let z = Float(i)*0.39 - 0.25 + random()*0.22
      let center = V3(35.8+random()*1.06,0.18,z)
      let height = 1.08 + random()*1.24
      let halfWidth = height * (0.42+random()*0.18)
      let axis = V3(random()*0.44-0.22,0,1)*halfWidth
      let up = V3(0.08,height,0)
      let vertices = [(center-axis,SIMD2<Float>(0,1)),(center+axis,[1,1]),
                      (center+up+axis,[1,0]),(center+up-axis,[0,0])].map {
        QuarterVertex($0.0,[1,0,0],$0.1,[1,1,1])
      }
      for idx in [0,1,2,0,2,3] { batches[.gardenUnderstory,default:[]].append(vertices[idx]) }
    }
    for _ in 0..<32 {
      let base = V3(35.62+random()*1.67,0.2,0.03+random()*9.3)
      let scale = 0.40+random()*0.98
      for j in 0..<10 {
        let theta = Float(j)*2.399+random()*0.45
        let dir = V3(cos(theta),0,sin(theta)), wing = V3(-dir.z,0,dir.x)
        let start = base+dir*0.07
        let length = (0.63+random()*0.41)*scale, width = length*(0.095+random()*0.10)
        let pigment = V3(0.060+random()*0.078,0.18+random()*0.15,0.045+random()*0.052)
        func leaf(_ t: Float,_ side: Float) -> V3 {
          let shape = sin(Float.pi*t)
          return start + dir*(length*t*(0.38+0.39*t)) + wing*(side*width*shape)
                   + V3(0,length*(1.56*t-0.91*t*t)+0.26*shape-abs(side)*0.047*shape,0)
        }
        for k in 0..<4 { for side: Float in [-1,1] {
          let t=Float(k)/4,next=Float(k+1)/4
          let a=leaf(t,0),b=leaf(t,side),c=leaf(next,side),d=leaf(next,0)
          // At either narrow end only one triangle has area.
          let normal=simd_normalize(simd_cross(c-a,d-b))*side
          for position in (k == 0 ? [a,c,d] : k == 3 ? [a,b,d] : [a,b,c,a,c,d]) {
            batches[.gardenLeaf,default:[]].append(QuarterVertex(position,normal,
              [position.x,position.z],pigment*(side < 0 ? 0.9 : 1)))
          }
        }}
      }
    }
  }
}
