import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Original skyline scenery. These are distant landmarks outside the
  /// surveyed approaches, with no new destinations or navigation rules.
  mutating func regionalLandmarks() {
    let summit = RegionalLandmarkPlan.summit
    let crown = RegionalLandmarkPlan.crown, descent = RegionalLandmarkPlan.descent
    for (index,ring) in [crown,descent].enumerated() {
      for i in ring.indices {
        if i == ring.count-1 && index == 1 { break }
        let a = summit+ring[i], b = summit+ring[(i+1)%ring.count]
        hillCurtain(a,b,rise:index == 0 ? 12 : 8)
        if index == 0 || i > 0 {
          hillBastion(a,radius:index == 0 ? 10 : 7, rise:index == 0 ? 18 : 13)
        }
      }
    }
    durbarHall(summit)
    for (i,center) in RegionalLandmarkPlan.hamlets.enumerated() {
      valleyHamlet(center, pattern:i)
    }
  }

  /// Battered sandstone walls step up the slope. Each flight has its own
  /// footing sampled on both faces, so steep descents still meet the terrain.
  private mutating func hillCurtain(_ a: RegionalAtlas.Point, _ b: RegionalAtlas.Point, rise: Float) {
    let length = simd_distance(a,b)
    let n = Int(ceil(length/15))
    let step = (b-a)/Float(n)
    let across = SIMD2(-step.y,step.x)*(2.45/simd_length(step))
    let buff = V3(0.72,0.455,0.254)
    for i in 0..<n {
      let p = a+step*Float(i), q = p+step
      let heights = [p-across,p+across,q-across,q+across,(p+q)/2].map { RegionalAtlas.meshGround($0) }
      let low = (heights.min() ?? 0)-3
      let high = (heights.max() ?? 0)+rise
      let stone = V3(0.504,0.226,0.13)*(i.isMultiple(of:2) ? 1 : 0.91)
      func point(_ u: Float, _ y: Float, _ span: Float) -> V3 {
        let xz = p+step*u+across*span
        return [xz.x,y,xz.y]
      }
      func course(_ from: Float, _ to: Float, _ base: Float, _ top: Float,
                  _ bottomWidth: Float, _ width: Float, _ color: V3) {
        let lower = [point(from,base,-bottomWidth),point(to,base,-bottomWidth),
                     point(to,base,bottomWidth),point(from,base,bottomWidth)]
        let upper = [point(from,top,-width),point(to,top,-width),point(to,top,width),point(from,top,width)]
        for j in 0..<4 {
          let k = (j+1)%4
          quad(lower[j],upper[j],upper[k],lower[k],.firedBrick,color)
        }
        quad(upper[0],upper[3],upper[2],upper[1],.firedBrick,color)
      }
      course(0,1,low,high-0.7,1.22,0.93,stone)
      course(0,1,high-0.7,high,1,1.09,buff)
      for j in 0..<4 {
        let u = (Float(j)+0.5)/4
        course(u-0.082,u+0.082,high,high+1.73,1,0.88,stone*1.13)
      }
    }
  }

  private mutating func hillBastion(_ center: RegionalAtlas.Point, radius: Float, rise: Float) {
    let samples = (0..<12).map { i -> Float in
      let a = Float(i)*(.pi/6)
      return RegionalAtlas.meshGround(center+SIMD2(cos(a),sin(a))*radius)
    }
    let base = (samples.min() ?? 0)-4
    let deck = (samples.max() ?? 0)+rise
    let stone = V3(0.531,0.246,0.128), coping = V3(0.815,0.544,0.335)
    let rings: [(Float,Float,V3)] = [
      (1.16,base,stone),(0.92,deck-4,stone),(0.99,deck-3.5,coping),
      (0.99,deck-0.8,stone),(1.04,deck,coping),(0.01,deck,stone*0.65)
    ]
    for i in 0..<12 {
      func point(_ j: Int, _ k: Int) -> V3 {
        let a = Float(j%12)*(.pi/6), r = radius*rings[k].0
        return [center.x+r*cos(a),rings[k].1,center.y+r*sin(a)]
      }
      for k in 1..<rings.count {
        quad(point(i,k-1),point(i,k),point(i+1,k),point(i+1,k-1),.firedBrick,rings[k].2)
      }
      let hub = V3(center.x,deck,center.y)
      for v in [hub,point(i+1,5),point(i,5)] {
        let vertex = QuarterVertex(v,[0,1,0],[v.x*0.5,v.z*0.5],stone*0.65)
        batches[.firedBrick,default:[]].append(vertex)
      }
      let a = Float(i)*(.pi/6)
      box([center.x+radius*0.927*cos(a),deck+0.95,center.y+radius*0.927*sin(a)],
          [2.15,1.9,2.15],.firedBrick,stone)
    }
  }

  private mutating func durbarHall(_ p: RegionalAtlas.Point) {
    let red = V3(0.57,0.236,0.126), pale = V3(0.85,0.62,0.35)
    let shadow = V3(0.064,0.038,0.022)
    var high = RegionalAtlas.meshGround(p), low = high
    for x: Float in [-39,0,39] {
      for z: Float in [-26,0,26] {
        let terrain = RegionalAtlas.meshGround(p+[x,z])
        high = max(high,terrain)
        low = min(low,terrain)
      }
    }
    let plinth = high+5
    box([p.x,(low-4+plinth)/2,p.y],[78,plinth-low+4,52],.firedBrick,red)
    box([p.x,plinth+0.6,p.y],[80,1.2,54],.limeRender,pale)
    box([p.x,plinth+10,p.y],[65,17.6,40],.limeRender,red)
    for level in 0..<2 {
      let y = plinth+Float(level)*8.8
      box([p.x,y+9.4,p.y],[74,1.2,49],.limeRender,pale)
      for s: Float in [-1,1] {
        for j in -5...5 {
          let x = p.x+Float(j)*5.85
          box([x,y+5,p.y+s*20.08],[4.25,6.1,0.22],.wood,shadow)
          box([x,y+8.38,p.y+s*20.08],[2.62,0.66,0.22],.wood,shadow)
          box([x+2.9,y+5,p.y+s*22.8],[1,7.6,1],.limeRender,pale)
        }
        for j in -3...3 {
          let z = p.y+Float(j)*5.32
          box([p.x+s*32.59,y+5,z],[0.24,6.1,3.6],.wood,shadow)
          box([p.x+s*35,y+5,z+2.65],[1,7.6,1],.limeRender,pale)
        }
      }
    }
    for x: Float in [-30,30] {
      for z: Float in [-18,18] {
        hillPavilion([p.x+x,plinth+18.8,p.y+z],scale:1)
      }
    }
    box([p.x,plinth+24,p.y],[29,10.4,20],.firedBrick,red)
    box([p.x,plinth+29.8,p.y],[32,1.2,23],.limeRender,pale)
    hillPavilion([p.x,plinth+30.4,p.y],scale:1.7)
  }

  /// Open-sided chhatris with projecting eaves and fluted lime cupolas.
  private mutating func hillPavilion(_ base: V3, scale: Float) {
    let ochre = V3(0.743,0.378,0.157), lime = V3(0.864,0.711,0.48)
    for i in 0..<8 {
      let a = Float(i)*(.pi/4)
      box(base+V3(4*cos(a),3,4*sin(a))*scale,V3(0.91,6,0.91)*scale,.limeRender,ochre)
    }
    box(base+V3(0,6.41,0)*scale,V3(11,0.82,11)*scale,.firedBrick,ochre)
    let dome: [(Float,Float)] = [(4.6,6.82),(4.87,7.7),(4.3,9.6),(2.61,11.13),(0.48,12.2)]
    for i in 0..<12 {
      func point(_ j: Int, _ k: Int) -> V3 {
        let a = Float(j%12)*(.pi/6)
        let (r,h) = dome[k]
        return base+V3(r*cos(a),h,r*sin(a))*scale
      }
      for k in 1..<dome.count {
        quad(point(i,k-1),point(i,k),point(i+1,k),point(i+1,k-1),.limeRender,
             i.isMultiple(of:2) ? lime : lime*0.88)
      }
    }
    box(base+V3(0,13.2,0)*scale,V3(1,2.3,1)*scale,.metal,[0.88,0.513,0.104])
  }

  private mutating func valleyHamlet(_ p: RegionalAtlas.Point, pattern: Int) {
    let tiles: [V3] = [[0.481,0.093,0.029],[0.256,0.166,0.124],[0.637,0.208,0.066]]
    let paints: [V3] = [[0.771,0.654,0.458],[0.335,0.542,0.531],[0.747,0.424,0.143]]
    for (i,offset) in RegionalLandmarkPlan.houses.enumerated() {
      let c = p+offset
      let floors = (i+pattern)%3 == 0 ? 2 : 1
      let h = Float(floors)*3.8
      let corners: [RegionalAtlas.Point] = [[-6,-4],[6,-4],[6,4],[-6,4]]
      let terrain = corners.map { RegionalAtlas.meshGround(c+$0) }
      let top = (terrain.max() ?? 0)+h
      let base = (terrain.min() ?? 0)-1.4
      let pigment = paints[(i+pattern)%3]
      let roof = tiles[(2*i+pattern)%3]
      let gable = top+0.588
      box([c.x,(gable+base)/2,c.y],[12,gable-base,8],.limeRender,pigment)
      for sign: Float in [-1,1] {
        let g = V3(c.x+sign*6,gable,c.y)
        let dz = V3(0,0,sign*4)
        for v in [g+dz,g-dz,g+V3(0,2.352,0)] {
          let vertex = QuarterVertex(v,[sign,0,0],[v.z*0.5,v.y*0.5],pigment)
          batches[.limeRender,default:[]].append(vertex)
        }
        let eave = V3(c.x,top,c.y+sign*5)
        let ridge = V3(c.x,top+2.94,c.y)
        let edge = V3(7.2*sign,0,0)
        quad(eave-edge,eave+edge,ridge+edge,ridge-edge,.firedBrick,roof)
        box(eave,[14.4,0.33,0.32],.wood,[0.182,0.081,0.035])
        for level in 0..<floors {
          for x: Float in [-3.8,0,3.8] {
            let y = top-2-Float(level)*3.8
            box([c.x+x,y,c.y+sign*4.04],[1.73,2.12,0.13],.wood,[0.065,0.043,0.027])
          }
        }
      }
      box([c.x,top+2.96,c.y],[14.4,0.36,0.39],.firedBrick,roof)
    }
  }
}
