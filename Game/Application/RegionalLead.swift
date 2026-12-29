import AegisCore
import simd

/// The fitted profiles belong to the two lead meshes. Household members that
/// share a resident's appearance retain their own biographical data.
enum RegionalLead: String, CaseIterable {
  case kavya = "Kavya", idris = "Idris"
  var age: Int { 25 }

  init?(rig: Skeleton) {
    guard rig.joints.count == RegionalSkinnedCast.articulatedJointCount else { return nil }
    switch rig.id {
    case 12001: self = .kavya
    case 12002: self = .idris
    default: return nil
    }
  }

  // Rest-space sections in metres. The fitted elbow bone is off-centre in
  // the reduced mesh. Scaling about it would pinch one side of the sleeve.
  private func reshape(_ source: V3, slot: UInt16, armWeight:Float) -> V3 {
    let sign: Float = source.x < 0 ? -1 : 1
    let x = abs(source.x), y = source.y, z = source.z
    let small = self == .kavya
    let height: Float = small ? 1.66 : 1.78
    let h = y/height
    func ramp(_ low:Float,_ high:Float,_ t:Float) -> Float { simd_smoothstep(low,high,t) }
    if slot == 4 {
      // Add ease through the seat and thigh. Fade out above the fly and
      // below the knees so the cuffs and footwear still meet.
      let ease = ramp(0.24,0.37,h)*(1-ramp(0.46,0.55,h))
      let fold = sin(h*87 + z*24 + x*15)
      let fullness = ease*(0.044+0.011*fold)
      let dx = (x-height*0.065)*fullness*ramp(0.015,0.08,x)
      return source + V3(sign*dx,0,z*fullness)
    }
    guard slot == 0 || slot == 3 else { return source }
    var point = source
    if slot == 3 && h < 0.72 {
      // Ease the shirt over the waist instead of tracing the body contour.
      // Preserve the common collar and keep the lower hem outside the belt.
      let waist = 1-ramp(0.57,0.71,h)
      let side = 1-ramp(0.109,0.14,x/height)
      let fold = sin(x*74+z*22+h*19)*0.002 + sin(x*41-z*12-h*23)*0.002
      let drape = waist*side
      point.x += sign*x*drape*0.035
      // Let the back panel hang closer to the seat. The rear cut is already
      // flared in the source garment. Extra ease there forms a rigid shelf.
      let back = (1-ramp(-0.146,-0.075,z))*(1-ramp(0.52,0.585,h))
      point.z += z*drape*(0.085+fold*6-0.119*back)
      point.y -= drape*ramp(0.045,0.10,x/height)*0.008
    }
    let limb = ramp(0.35,0.85,armWeight)
    if small {
      // The inside of the reduced elbow sits medial to the fitted joint.
      // Ease sleeve and skin together and taper into the wrist and shoulder.
      let elbow = ramp(0.937,1.042,y)*(1-ramp(1.125,1.305,y))
      let inside = ramp(0.126,0.182,x)*(1-0.5*ramp(0.195,0.271,x))
      point.x += sign*0.018*limb*elbow*inside
    }
    let arm = limb*ramp(0.105,0.141,x/height)*(1-ramp(0.698,0.772,h))
    guard arm > 0 else { return point }
    let wrist: V3 = small ? [0.35192,0.91964,0.01992] : [0.37736,0.98612,0.02136]
    let axis = simd_normalize(small ? V3(0.396,-0.857,0.330) : V3(0.331,-0.792,0.513))
    let inward = simd_normalize(small ? V3(-0.917,-0.353,0.183) : V3(-0.937,-0.341,0.078))
    let across = simd_normalize(simd_cross(inward,axis))
    let delta = V3(x,y,z)-wrist
    let t = simd_dot(delta,axis)
    let palm = ramp(0.045,0.13,t)
    let fingers = ramp(0.15,0.206,t)
    let forearm = 1-ramp(-0.18,0.028,t)
    // Preserve longitudinal reach. Add soft tissue to the narrow palm
    // without widening the spacing of the five articulated fingers.
    let center:Float = small ? 0.016+0.024*forearm : 0.012
    let depth:Float = small ? -0.011+0.009*forearm : 0.019+0.024*forearm
    let thickness:Float = small ? 0.29-0.08*forearm : 0.19-0.05*forearm
    let bulge = (simd_dot(delta,inward)-center)*(thickness-0.065*palm)*(1-0.55*fingers)
    let width = (simd_dot(delta,across)-depth)*(small ? 0.16 : 0.10)*(1-0.92*palm)
    var offset = inward*bulge + across*width
    // Recenter the forearm around its actual load-bearing line.
    if small { offset -= inward*(0.017*forearm+0.005*(1-palm)) }
    offset.x *= sign
    return point + offset*arm
  }

  // The reduced elbow section is eccentric to the fitted bone, especially
  // along the bend. Store the tapered radial vector once, in metres. The
  // renderer uses the current skin matrix to restore lost cross-section.
  func elbowRadius(_ point: V3, influence: SkinBinding.Influences) -> V3? {
    let left = point.x > 0
    let upper: UInt16 = left ? 7 : 11
    var pair: Float = 0
    for k in 0..<4 where influence.jointIndices[k] == upper || influence.jointIndices[k] == upper+1 {
      pair += influence.weights[k]
    }
    guard pair > 0.65 else { return nil }
    let mirror: V3 = [left ? 1 : -1,1,1]
    let center: V3 = self == .kavya ? [0.2695,1.083,-0.029] : [0.300,1.170,0.002]
    let axis = simd_normalize(self == .kavya ? V3(0.193,-0.380,0.027) : V3(0.191,-0.408,0.028))
    let delta = point*mirror-center
    let along = simd_dot(delta,axis)
    let side = delta-axis*along
    let region = 1-simd_smoothstep(Float(0.025),0.110,abs(along))
    let fit = region * simd_smoothstep(Float(0.65),0.93,pair)
    guard fit > 0, simd_length_squared(side)<0.095*0.095 else { return nil }
    return side*mirror*fit
  }

  func refit(_ bindings: [SkinBinding]) -> [SkinBinding]? {
    guard bindings.count == 5, bindings.allSatisfy({ RegionalLead(rig:$0.skeleton) == self }) else { return nil }
    var output = [SkinBinding]()
    for part in bindings {
      let mesh = part.mesh
      var vertices = mesh.vertices
      for sub in mesh.submeshes where [0,3,4].contains(sub.material.rawValue) {
        let slot = sub.material.rawValue
        for idx in Set(mesh.indices[sub.indexRange]) {
          let i = Int(idx), v = mesh.vertices[i]
          // Flared hems can reach the same lateral position as a sleeve.
          let influence = part.influences[i]
          var armWeight:Float = 0
          for k in 0..<4 {
            let j = influence.jointIndices[k]
            if (6...13).contains(j) || j >= 22 { armWeight += influence.weights[k] }
          }
          let p = v.position, q = reshape(p,slot:slot,armWeight:armWeight)
          guard q != p else { continue }
          // Transport the original smooth normal by the local cofactor.
          func derivative(_ direction:V3) -> V3 {
            let d = direction*0.00025
            return (reshape(p+d,slot:slot,armWeight:armWeight)-reshape(p-d,slot:slot,armWeight:armWeight))*2000
          }
          let a = derivative([1,0,0]), b = derivative([0,1,0]), c = derivative([0,0,1])
          let n = v.normal
          let normal = simd_cross(b,c)*n.x + simd_cross(c,a)*n.y + simd_cross(a,b)*n.z
          guard simd_length_squared(normal)>0.0001, simd_distance(q,p)<0.045 else { return nil }
          vertices[i] = .init(position:q,normal:simd_normalize(normal),uv:v.uv,tangent:v.tangent)
        }
      }
      guard let mesh = SceneMesh(vertices:vertices,indices:mesh.indices,materials:mesh.materials,submeshes:mesh.submeshes),
            let binding = SkinBinding(skeleton:part.skeleton,mesh:mesh,influences:part.influences) else { return nil }
      output.append(binding)
    }
    return output
  }
}
