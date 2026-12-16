import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// Single static draw set outside the streamed window. This two-lane
  /// distributor joins two closed, multilevel parking buildings.
  mutating func regionalFlyover() {
    let path = RegionalFlyover.spine
    guard !path.isEmpty else { return }
    let half = RegionalFlyover.halfWidth
    let up = V3(0,1,0)
    let zinc = V3(0.26,0.31,0.34), iron = V3(0.072,0.093,0.105)
    let cement = V3(0.41,0.397,0.354), tar = V3(0.085,0.094,0.102)
    let ochre = V3(0.86,0.472,0.054), white = V3(0.79,0.765,0.666)
    // Keep an open view of the upper storeys from the promenade. The soffit
    // clears the unmodified terrain along both edges, including the bends.
    let level = max(15.5,RegionalAtlas.ground([1184,210])+10.6)
    var lateral = [V3]()
    for i in path.indices {
      let d = simd_normalize(path[min(i+1,path.count-1)]-path[max(i-1,0)])
      lateral.append([-d.y,0,d.x])
    }
    func at(_ i: Int, _ across: Float, _ h: Float) -> V3 {
      let p = path[i]
      return V3(p.x,level+h,p.y)+lateral[i]*across
    }

    for i in 1..<path.count {
      let j = i-1
      let joint = i.isMultiple(of:4)
      let stone = cement * (0.89 + 0.035*Float((i/4)%4))
      // A shallow box girder, darker webs and a narrow reveal below the
      // cantilever. Shared ribbon endpoints stay identical across spans.
      quad(at(j,-4,0),at(j,4,0),at(i,4,0),at(i,-4,0),.asphalt,tar)
      quad(at(j,-3,-1.68),at(i,-3,-1.68),at(i,3,-1.68),at(j,3,-1.68),.castConcrete,iron)
      let paint = at(j,0,0.025), next = at(i,0,0.025)
      let end = paint + (next-paint)*0.48
      let stripe = lateral[j]*0.078
      quad(paint-stripe,paint+stripe,end+stripe,end-stripe,.marking,white)
      for side: Float in [-1,1] {
        func point(_ k: Int, _ x: Float, _ y: Float) -> V3 { at(k,x*side,y) }
        func course(_ a: Float, _ y: Float, _ b: Float, _ h: Float, _ finish: Finish, _ color: V3) {
          let p = point(j,a,y), q = point(j,b,h), r = point(i,b,h), s = point(i,a,y)
          if side > 0 { quad(p,q,r,s,finish,color) } else { quad(q,p,s,r,finish,color) }
        }
        course(3.67,-0.48,3,-1.68,.castConcrete,stone*0.53)
        course(half,-0.33,3.67,-0.48,.castConcrete,stone*0.37)
        course(half,0.13,half,-0.33,.castConcrete,stone)
        course(3.61,0.024,3.76,0.024,.marking,ochre)
        course(4,0,4,0.16,.castConcrete,stone)
        course(4,0.16,5.18,0.16,.cement,stone*1.19)
        course(5.18,0.16,5.29,0.88,.castConcrete,stone)
        course(5.29,0.88,half,0.88,.castConcrete,white)
        course(half,0.88,half,0.13,.castConcrete,stone*0.83)
        course(half+0.025,0.61,half+0.025,0.45,.painted,iron)
        course(5.31,1.19,5.54,1.19,.metal,zinc)
        course(5.54,1.19,5.54,1.06,.metal,iron)
        for t: Float in [0,0.5] {
          let rail = point(j,5.43,0.99)
          let anchor = rail+(point(i,5.43,0.99)-rail)*t
          box(anchor,[0.14,0.36,0.14],.metal,zinc)
        }
        if joint {
          box(point(i,half+0.04,0.32),[0.24,1.42,0.17],.metal,zinc)
          box(point(i,half+0.14,0.54),[0.22,0.29,0.12],.painted,ochre)
        }
      }
    }

    for (number,foot) in RegionalFlyover.obstacles.enumerated() {
      let i = number*RegionalFlyover.supportInterval
      let bottom = RegionalAtlas.meshGround(path[i])-1.8
      let top = level-1.68
      let extent = foot.upper-foot.lower
      let h = top-bottom
      let root = at(i,0,-1.68)
      box(root-up*(h/2),[extent.x,h,extent.y],.castConcrete,cement*0.82)
      if i == 0 || i == path.count-1 {
        // Closed roof access hides the ends of the elevated carriageway.
        box(root+up*0.81,[14,1.62,16],.castConcrete,cement)
        for side: Float in [-1,1] {
          box(root+[0,4,side*6.54],[14,4.8,2.9],.limeRender,cement)
          for j in 0..<3 {
            let sill = root+[0,-1.3-Float(j)*3.15,side*8.03]
            box(sill,[12.8,1.58,0.1],.window,iron)
            box(sill-up*0.89,[14,0.22,0.45],.castConcrete,white)
          }
        }
        box(root+up*6.48,[14.44,0.39,16.45],.metal,zinc)
        let blind: Float = i == 0 ? -3.9 : 3.9
        box(root+[blind,4,0],[0.35,4.8,10.31],.metal,iron)
        continue
      }
      // A bearing sits between the flared pier cap and the girder.
      box(root-up*0.02,[2.13,0.11,5.74],.metal,iron)
      box(root-up*0.59,[2.46,1.09,6.55],.castConcrete,cement)
      box(root-up*1.16,[2.49,0.19,5.17],.painted,iron)
      // Flared haunches take the bearing load down to the narrow pier.
      // Paint the lower return flush with the existing ground reservation.
      for side: Float in [-1,1] {
        let edge = V3(0,0,side)
        let x = V3(side*1.18,0,0)
        let high = root + edge*3.24 - up*1.1
        let low = root + edge*1.66 - up*3.84
        quad(low-x,low+x,high+x,high-x,.castConcrete,cement*0.67)
        let back = root + edge*1.66 - up*1.1
        for face: Float in [-1,1] {
          let points = face > 0 ? [low,back,high] : [low,high,back]
          for p in points {
            let v = QuarterVertex(p+x*face,[side*face,0,0],[p.z,p.y],cement*0.83)
            batches[.castConcrete,default:[]].append(v)
          }
        }
        let faceZ = root.z+side*(extent.y/2+0.014)
        let toe = V3(root.x,RegionalAtlas.meshGround([root.x,faceZ])+0.08,faceZ)
        for k in 0...1 {
          let a = toe+up*(Float(k)*0.49)
          let b = a+up*0.49
          quad(a-x,a+x,b+x,b-x,.painted,k==0 ? iron : ochre)
        }
      }
      // A lamp over the outer lane at each bearing. Short staggered arms
      // keep the rhythm visible on the reverse bend without a wall of posts.
      let sign: Float = number.isMultiple(of:2) ? 1 : -1
      let footLamp = at(i,sign*4.91,0.16)
      box(footLamp+up*0.46,[0.31,0.92,0.31],.metal,iron)
      box(footLamp+up*3.93,[0.14,7.86,0.14],.metal,zinc)
      let head = footLamp+[0,7.79,-sign*1.87]
      box(head+[0,0,sign*0.94],[0.16,0.14,2.02],.metal,zinc)
      box(head,[0.47,0.24,1.19],.metal,iron)
      box(head-up*0.14,[0.42,0.085,1.05],.streetLamp,[0.79,0.735,0.54])
    }
  }
}
