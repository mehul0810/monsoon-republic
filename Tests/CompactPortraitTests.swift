import AegisAssets
import AegisCore
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class CompactPortraitTests: XCTestCase {
  @MainActor func testMeasuredCheekAndNasalRidgesOnStandardHead() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion", extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    let actor = try XCTUnwrap(cast.actors["kavya"])
    var face = [V3]()
    for part in actor.parts {
      let mesh = part.binding.mesh
      for s in mesh.submeshes where s.material.rawValue == 1 {
        face += mesh.indices[s.indexRange].map { CompactPortrait.contour(mesh.vertices[Int($0)]).position }
      }
    }
    // Frontmost actual triangles. Back walls of the mouth also cross some rays.
    func depth(_ x: Float, _ y: Float) throws -> Float {
      var z: Float?
      for i in stride(from:0,to:face.count,by:3) {
        let p = face[i], u = face[i+1]-p, v = face[i+2]-p
        let d = V3(x,y,0)*0.001-p
        let det = u.x*v.y - u.y*v.x
        guard abs(det)>1e-12 else { continue }
        let a = (d.x*v.y-d.y*v.x)/det, b = (u.x*d.y-u.y*d.x)/det
        if a>=0 && b>=0 && a+b<=1 {
          z = max(z ?? 0,p.z+a*u.z+b*v.z)
        }
      }
      return try XCTUnwrap(z)*1000
    }
    for x: Float in [-45,-40,-35,-30] {
      for y: Float in [1506,1508,1510,1512,1514,1516] {
        let chord = try (depth(x,y-8)+depth(x,y+8))*0.5
        XCTAssertLessThan(try depth(x,y)-chord,3.25)
      }
    }
    let asymmetry = try abs(depth(15,1505)-depth(-15,1505))
    XCTAssertLessThan(asymmetry,6.0)
    XCTAssertEqual(try depth(0,1520),173.1,accuracy:0.15)
  }

  func testHigherSocketProfileRecoversSourceDepthWithoutFoldingFaces() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let url = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:url,useHighFidelityHero:false)
    // The six heads share a topology but retain their individual depths.
    let tips: [String:Float] = ["idris":0.186628,"mahesh":0.186351,"bisi":0.184670,
                               "lin":0.189060,"dev":0.182310,"omar":0.186513]
    var higher = 0
    for (name,actor) in cast.actors where actor.skin == "idris-photo" {
      let parts = actor.parts.map(\.binding)
      let profiles = CompactPortrait.profiles(parts,highSockets:true)
      let tip = try XCTUnwrap(profiles.values.map(\.position.z).max())
      XCTAssertEqual(tip,try XCTUnwrap(tips[name]),accuracy:0.00001,name)
      if name == "idris" { XCTAssertEqual(tip,0.1867,accuracy:0.0002) }
      higher += 1
      var changed = 0
      for part in parts {
        let mesh = part.mesh
        for s in mesh.submeshes where s.material.rawValue == 1 {
          for offset in stride(from:s.indexRange.lowerBound,to:s.indexRange.upperBound,by:3) {
            let before = mesh.indices[offset..<(offset+3)].map { mesh.vertices[Int($0)].position }
            let after = before.map { profiles[$0]?.position ?? $0 }
            if before == after { continue }
            changed += 1
            func face(_ p: [V3]) -> V3 { simd_normalize(simd_cross(p[1]-p[0],p[2]-p[0])) }
            XCTAssertGreaterThan(simd_dot(face(before),face(after)),0.90,name)
            for (a,b) in zip(before,after) {
              XCTAssertEqual(a.x,b.x)
              XCTAssertEqual(a.y,b.y)
              XCTAssertTrue((0...0.016).contains(a.z-b.z))
            }
          }
        }
      }
      XCTAssertGreaterThan(changed,0,name)
    }
    XCTAssertEqual(higher,6)
  }

  @MainActor func testGreetingSmileLiftsBothCornersAndPreservesLidsAndTriangleOrientation() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let fit = try XCTUnwrap(QuarterPlayRenderer.PortraitFit(
        eyes:QuarterPlayRenderer.fittedEyes(actor),skin:actor.skin,hero:false))
      let parts = actor.parts.map(\.binding)
      let profiles = CompactPortrait.profiles(parts,highSockets:fit.highSockets)
      var deltas = [V3:V3]()
      var corners = Set<Bool>()
      let mouth = fit.anatomy.mouth
      for part in parts {
        let m = part.mesh
        let vertices = m.vertices.map { v in
          fit.lid(profiles[v.position]?.apply(to:v) ?? (fit.compact ? CompactPortrait.contour(v) : v))
        }
        let travel = vertices.map { CompactPortrait.response($0,anatomy:fit.anatomy) }
        for s in m.submeshes where s.material.rawValue == 1 {
          for raw in Set(m.indices[s.indexRange]) {
            let i = Int(raw), p = vertices[i].position, change = travel[i]
            if let previous = deltas[p] { XCTAssertEqual(change,previous,name) }
            deltas[p] = change
            XCTAssertLessThan(simd_length(change),0.0045)
            if p.y > fit.anatomy.eye(for:p.x).y-0.014 { XCTAssertEqual(change,.zero) }
            if abs(p.y-mouth.y) < 0.006 && abs(p.x-mouth.x) > 0.018 &&
                p.z > mouth.z-0.024 && change.y > 0.0025 { corners.insert(p.x > mouth.x) }
          }
          for offset in stride(from:s.indexRange.lowerBound,to:s.indexRange.upperBound,by:3) {
            let ids = m.indices[offset..<(offset+3)].map(Int.init)
            if ids.allSatisfy({ travel[$0] == .zero }) { continue }
            func face(_ t: Float) -> V3 {
              let p = ids.map { vertices[$0].position+t*travel[$0] }
              return simd_cross(p[1]-p[0],p[2]-p[0])
            }
            let rest = face(0)
            for t: Float in [0.25,0.5,0.75,1] {
              XCTAssertGreaterThan(simd_dot(rest,face(t)),0.7*simd_length_squared(rest),name)
            }
          }
        }
      }
      XCTAssertEqual(corners,[true,false],name)
    }
  }

  // Orthographic sightlines to actual fitted pigment samples in a front
  // camera. A changed pixel count alone does not detect skin over the iris.
  @MainActor func testJawFollowsTheHeadThroughGreetingWithoutFoldingOrSplittingTheCollar() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    var poses = [RegionalSkeletalMotion.Input]()
    for a: Float in [-0.5,-0.25,0,0.25,0.5] {
      for b: Float in [-0.2,0,0.2] {
        poses.append(.init(gesture:1,bodyAngles:[0.12,0.1,0.13,0.21],headAngles:[a,b,0.07],neckRoll:0.04,ribYaw:0.03))
      }
    }
    let layout = try DistrictLayout.loadRegion()
    var s = try IdrisPlaytestStart.session(layout)
    s.facing += 0.48
    s.input.key(14,pressed:true)
    for k in 1...144 {
      s.advance(StreetSimulation.fixedStep)
      if k == 4 { s.input.key(14,pressed:false) }
      if k%6 == 0 {
        poses.append(.init(cycle:s.gait/(2 * .pi),weight:s.stride,gait:s.gaitBlend,idlePhase:s.time/3.4,
          turn:s.regionalTurnWeight,crouch:s.crouch,jump:s.legPosePhase,squat:s.squat,gesture:s.kavyaGreetingWeight,
          bodyAngles:s.upperBody.angles,headAngles:s.upperBody.headAngles,
          neckRoll:s.upperBody.neckRoll,ribYaw:s.upperBody.ribYaw))
      }
    }
    XCTAssertEqual(poses.count,39)
    // Exercise both donors with identical turns and the actual greeting inputs.
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let high = actor.skin == "idris-photo"
      let palettes = try poses.map { try XCTUnwrap(actor.motion.palette(input:$0)) }
      var body = Set<V3>()
      for part in actor.parts {
        let m = part.binding.mesh
        for sub in m.submeshes where sub.material.rawValue == 0 {
          for i in m.indices[sub.indexRange] { body.insert(m.vertices[Int(i)].position) }
        }
      }
      var count = 0, shared = Set<V3>()
      var alignment: Float = 1, ratio: Float = 1
      for part in actor.parts {
        let binding = part.binding, mesh = binding.mesh
        for sub in mesh.submeshes where sub.material.rawValue == 1 {
          let vertices = mesh.vertices
          let fitted = vertices.enumerated().map {
            CompactPortrait.jaw($0.element.position,binding.influences[$0.offset],highSockets:high)
          }
          var changed = Set<Int>()
          for i in Set(mesh.indices[sub.indexRange].map(Int.init)) {
            let p = vertices[i].position
            if body.contains(p) {
              shared.insert(p)
              XCTAssertEqual(fitted[i],binding.influences[i])
            }
            if fitted[i] != binding.influences[i] { changed.insert(i) }
          }
          let faces = stride(from:sub.indexRange.lowerBound,to:sub.indexRange.upperBound,by:3).compactMap { i -> [Int]? in
            let f = mesh.indices[i..<(i+3)].map(Int.init)
            return f.contains(where:changed.contains) ? f : nil
          }
          guard !faces.isEmpty else { continue }
          let used = Set(faces.flatMap { $0 })
          count += faces.count
          for palette in palettes {
            var pos = [Int:V3](), norm = [Int:V3]()
            for i in used {
              let w = fitted[i]
              var p = V4.zero, n = V4.zero
              for k in 0..<4 where w.weights[k] > 0 {
                let m = palette[Int(w.jointIndices[k])]
                p += (m * V4(vertices[i].position,1)) * w.weights[k]
                n += (m * V4(vertices[i].normal,0)) * w.weights[k]
              }
              pos[i] = [p.x,p.y,p.z]
              norm[i] = simd_normalize(V3(n.x,n.y,n.z))
            }
            for f in faces {
              let a = f[0], b = f[1], c = f[2]
              let face = simd_cross(pos[b]!-pos[a]!,pos[c]!-pos[a]!)
              let old = simd_cross(vertices[b].position-vertices[a].position,vertices[c].position-vertices[a].position)
              let cosine = simd_dot(simd_normalize(face),simd_normalize(norm[a]!+norm[b]!+norm[c]!))
              guard cosine.isFinite else { return XCTFail("Degenerate jaw triangle on \(name)") }
              alignment = min(alignment,cosine)
              ratio = min(ratio,simd_length(face)/simd_length(old))
            }
          }
        }
      }
      XCTAssertEqual(shared.count,53)
      XCTAssertGreaterThan(count,190)
      XCTAssertGreaterThan(alignment,0.7)
      XCTAssertGreaterThan(ratio,0.40)
    }
  }

  @MainActor func testCompactIrisesRemainVisibleDuringGreetingAndHeadTurns() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion", extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:false)
    var tested = 0, higher = 0
    for (name,actor) in cast.actors.sorted(by: { $0.key < $1.key }) {
      tested += 1
      let eyes = QuarterPlayRenderer.fittedEyes(actor)
      let fit = try XCTUnwrap(QuarterPlayRenderer.PortraitFit(eyes:eyes,skin:actor.skin,hero:false))
      XCTAssertEqual(fit.compact,actor.skin == "kavya-photo")
      XCTAssertEqual(fit.highSockets,actor.skin == "idris-photo")
      XCTAssertTrue(fit.fittedLids)
      if fit.highSockets { higher += 1 }
      let parts = actor.parts.map(\.binding)
      let profiles = CompactPortrait.profiles(parts,highSockets:fit.highSockets)
      XCTAssertFalse(profiles.isEmpty,name)
      let groove = profiles.filter { CompactPortrait.philtrumDepth($0.key,high:fit.highSockets) > 0 }
      XCTAssertFalse(groove.isEmpty,name)
      for part in parts {
        let mesh = part.mesh
        for sub in mesh.submeshes where sub.material.rawValue == 1 {
          for raw in Set(mesh.indices[sub.indexRange]) {
            let source = mesh.vertices[Int(raw)]
            let p = source.position
            let depth = CompactPortrait.philtrumDepth(p,high:fit.highSockets)
            guard depth > 0 else { continue }
            let prior = fit.highSockets ? CompactPortrait.nasalDepth(p) : CompactPortrait.contour(source).position
            let fitted = try XCTUnwrap(profiles[p]).apply(to:source)
            XCTAssertEqual(fitted.position.z,prior.z-depth,accuracy:0.000001)
            XCTAssertEqual(fitted.uv,source.uv)
          }
        }
      }
      for (p,profile) in groove {
        let depth = CompactPortrait.philtrumDepth(p,high:fit.highSockets)
        XCTAssertLessThanOrEqual(depth,0.00055)
        XCTAssertLessThan(profile.position.z,p.z)
        XCTAssertEqual(profile.position.x,p.x)
        XCTAssertEqual(profile.position.y,p.y)
      }
      let center: Float = fit.highSockets ? 0.005 : 0.001
      let mouth: Float = fit.highSockets ? 1.6026 : 1.4896
      for y in [mouth,mouth+0.007,mouth+0.023] {
        XCTAssertEqual(CompactPortrait.philtrumDepth([center,y,0.15],high:fit.highSockets),0)
      }
      let brows = CompactPortrait.brows(parts,highSockets:fit.highSockets)
      XCTAssertEqual(brows.count,28,name)
      XCTAssertEqual(brows.values.filter { $0.vertex.uv.y == 1 }.count,14)
      for (source,fitted) in brows {
        if fit.compact {
          XCTAssertLessThan(fitted.vertex.position.z,source.z)
          XCTAssertLessThan(source.z-fitted.vertex.position.z,0.005)
        } else {
          XCTAssertLessThan(abs(fitted.vertex.position.z-source.z),0.0061)
        }
        XCTAssertEqual(fitted.vertex.position.x,source.x)
        XCTAssertEqual(fitted.vertex.position.y,source.y)
        XCTAssertTrue((0.48...0.75).contains(fitted.head))
      }
      let eyesMesh = try XCTUnwrap(CompactEyes(fit))
      XCTAssertLessThan(eyesMesh.points.count,5200)
      XCTAssertTrue(eyesMesh.indices.allSatisfy { Int($0) < eyesMesh.points.count })
      XCTAssertTrue(eyesMesh.indices.count.isMultiple(of:3))
      let lens = eyesMesh.points.filter { $0.tint.w == CompactEyes.Surface.cornea.rawValue }
      let lids = eyesMesh.points.filter { $0.tint.w == CompactEyes.Surface.lid.rawValue }
      XCTAssertEqual(lens.count,2*33*9)
      XCTAssertEqual(lids.count,2*33*10)
      XCTAssertTrue(lens.allSatisfy { $0.tint == V4(eyes[$0.p.x < 0 ? 0 : 1].axis,0) })
      for col in 0..<66 {
        let lower = lids[col*10], upper = lids[col*10+5]
        XCTAssertGreaterThan(upper.p.y,lower.p.y)
        XCTAssertGreaterThan(lower.p.y+lower.tint.y,upper.p.y+upper.tint.y)
      }
      for a: Float in [-0.39,0,0.39] {
        let pose = try XCTUnwrap(actor.motion.palette(input:.init(gesture:0.65,headAngles:[a,0.06,0])))
        let socket = CompactPortrait.socket(neck:pose[4],head:pose[5])
        var surfaces = [V3]()
        for part in actor.parts {
          let skin = part.binding
          for s in skin.mesh.submeshes where s.material.rawValue == 1 {
            for raw in skin.mesh.indices[s.indexRange] {
              let i = Int(raw)
              let src = skin.mesh.vertices[i]
              let fixed = profiles[src.position]?.apply(to:src) ?? (fit.compact ? CompactPortrait.contour(src) : src)
              if a == 0 && fixed.position != src.position {
                XCTAssertEqual(fixed.uv,src.uv)
                XCTAssertEqual(simd_length(fixed.normal),1,accuracy:0.0001)
                XCTAssertLessThan(fixed.position.z,src.position.z)
                XCTAssertLessThan(src.position.z-fixed.position.z,0.043)
              }
              let v = fit.lid(fixed).position
              let inf = skin.influences[i]
              var q = SIMD4<Float>.zero
              for j in 0..<4 {
                let h = pose[Int(inf.jointIndices[j])]
                q += (h * SIMD4(v,1)) * inf.weights[j]
              }
              surfaces.append(V3(q.x,q.y,q.z))
            }
          }
        }
        func clear(_ p: V3) -> Bool {
          for i in stride(from:0,to:surfaces.count,by:3) {
            let a = surfaces[i], b = surfaces[i+1], c = surfaces[i+2]
            let ab = b-a, ac = c-a, ap = p-a
            let determinant = ab.x*ac.y - ab.y*ac.x
            if abs(determinant) < 1e-12 { continue }
            let u = (ap.x*ac.y - ap.y*ac.x)/determinant
            let v = (ab.x*ap.y - ab.y*ap.x)/determinant
            if u >= 0 && v >= 0 && u+v <= 1 && u*ab.z+v*ac.z > ap.z { return false }
          }
          return true
        }
        for eye in eyes {
          let center = eye.pivot + fit.shift
          var count = 0
          for x in -2...2 {
            for y in -2...2 {
              let p = center + SIMD3(Float(x)*0.0015,Float(y)*0.0015,0.0115)
              let src = SceneMesh.Vertex(position:p-fit.shift,normal:[0,0,1])
              let pigment = try XCTUnwrap(fit.vertex(src,iris:true))
              let q = socket * SIMD4(pigment.position,1)
              let visible = clear(V3(q.x,q.y,q.z))
              if x == 0 && y == 0 { XCTAssertTrue(visible,"\(name) yaw \(a)") }
              if visible { count += 1 }
            }
          }
          XCTAssertGreaterThanOrEqual(count,20,"\(name) yaw \(a)")
        }
      }
    }
    XCTAssertEqual(tested,12)
    XCTAssertEqual(higher,6)
  }
}
