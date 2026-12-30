import AegisCore
import Foundation
import MonsoonAssets
import MonsoonWorld
import XCTest
import simd
@testable import MonsoonApplication

final class LeadFitTests: XCTestCase {
  private func cast(hero:Bool) throws -> RegionalSkinnedCast {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    return try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:hero)
  }

  private func standardCast() throws -> RegionalSkinnedCast { try cast(hero:false) }

  func testHouseholdCheekEnvelopeOnBothFittedHeads() throws {
    let cast = try standardCast()
    for name in ["elena","mahesh","lin","bisi","omar","sofia"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let high = actor.skin == "idris-photo"
      let bindings = actor.parts.map { $0.binding }
      let profiles = CompactPortrait.profiles(bindings,highSockets:high)
      let groom = CompactGroom(bindings)
      var moved = Set<V3>()
      for part in bindings {
        let mesh = part.mesh
        for sub in mesh.submeshes where sub.material.rawValue == 1 {
          let positions = mesh.indices[sub.indexRange].map { index -> V3 in
            let v = mesh.vertices[Int(index)]
            let skin = profiles[v.position]?.apply(to:v) ?? (high ? v : CompactPortrait.contour(v))
            return skin.position
          }
          for x: Float in [-0.0024,0.0024] {
            for z: Float in [-0.0018,0.0018] {
              func shaped(_ p: V3) -> V3 {
                let side: Float = p.x < 0 ? -1 : 1
                let center = V3(side*0.048,high ? 1.599 : 1.488,high ? 0.148 : 0.139)
                let mask = max(0,1-simd_length_squared((p-center)/V3(0.016,0.043,0.040)))
                return p + V3(side*x,0,z)*(mask*mask)
              }
              for i in stride(from:0,to:positions.count,by:3) {
                let a = positions[i], b = positions[i+1], c = positions[i+2]
                let d = shaped(a), e = shaped(b), f = shaped(c)
                guard a != d || b != e || c != f else { continue }
                let normal = simd_cross(b-a,c-a)
                if simd_length_squared(normal) > 1e-18 {
                  XCTAssertGreaterThan(simd_dot(normal,simd_cross(e-d,f-d)),0,name)
                }
                for j in i..<(i+3) where simd_distance(positions[j],shaped(positions[j])) > 0.001 {
                  let p = positions[j]
                  moved.insert(p)
                  XCTAssertGreaterThan(abs(p.x),0.032)
                  XCTAssertLessThan(p.y,high ? 1.643 : 1.532)
                  let raw = mesh.indices[sub.indexRange.lowerBound+j]
                  XCTAssertNil(groom?.undercoat[mesh.vertices[Int(raw)].position])
                }
              }
            }
          }
        }
      }
      XCTAssertGreaterThan(moved.count,8,name)
    }
  }

  func testFreeFingertipsMoveOnTheFittedSkinWithoutMovingTheGrip() throws {
    let cast = try standardCast()
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let motion = actor.motion, rig = motion.skeleton
      let dressed = try XCTUnwrap(CompactGarment.dressed(actor.parts.map { $0.binding },highSockets:name=="idris"))
      let fitted = try XCTUnwrap(motion.lead?.refit(dressed.bindings))
      // Use the visible skin dominated by each distal joint. Measure it in
      // wrist space so swinging the whole arm cannot pass this test.
      let tips = [27,30,33,36,42,45,48,51]
      var samples = [Int:[(V4,SkinBinding.Influences)]]()
      for part in fitted {
        for sub in part.mesh.submeshes where sub.material.rawValue == 0 {
          for raw in part.mesh.indices[sub.indexRange] {
            let i = Int(raw), skin = part.influences[i]
            for lane in 0..<4 where skin.weights[lane] > 0.5 {
              let tip = Int(skin.jointIndices[lane])
              if tips.contains(tip) {
                samples[tip,default:[]].append((V4(part.mesh.vertices[i].position,1),skin))
              }
            }
          }
        }
      }
      let bindHip = rig.inverseBindMatrices[1].inverse.columns.3
      let idle = try XCTUnwrap(motion.pose(input:.init()))
      let wheel = try XCTUnwrap(motion.steeringPose(.init(seat:1)))
      for weight: Float in [0,1] {
        var tracks = [Int:[V4]]()
        var relativeCurls = [Int:[Float]]()
        for frame in 0...16 {
          let t = Float(frame)/16
          let pose = try XCTUnwrap(motion.pose(input:.init(cycle:t,weight:weight,idlePhase:t)))
          let palette = try XCTUnwrap(rig.skinningMatrices(for:pose))
          let hip = palette[1] * bindHip
          for (wrist,first) in [(9,22),(13,37)] {
            let inverse = palette[wrist].inverse
            if weight == 0 {
              XCTAssertEqual(pose.locals[first..<(first+3)],idle.locals[first..<(first+3)])
              // The index and little finger must not open and close in unison.
              func bend(_ j: Int) -> Float {
                let rest = simd_quatf(vector:rig.joints[j].restLocal.rotationXYZW)
                return (rest.inverse * simd_quatf(vector:pose.locals[j].rotationXYZW)).angle
              }
              relativeCurls[wrist,default:[]].append(bend(first+4)/bend(first+13))
              let held = try XCTUnwrap(motion.closing(pose,wrist:wrist))
              XCTAssertEqual(held.locals[first..<(first+15)],wheel.locals[first..<(first+15)])
            }
            for tip in stride(from:first+5,through:first+14,by:3) {
              let patch = try XCTUnwrap(samples[tip])
              var center = V4.zero
              for (p,skin) in patch {
                for k in 0..<4 where skin.weights[k] > 0 {
                  center += (palette[Int(skin.jointIndices[k])] * p) * skin.weights[k]
                }
              }
              center /= Float(patch.count)
              if abs(center.z-hip.z) < 0.125 {
                let side: Float = wrist == 9 ? 1 : -1
                XCTAssertGreaterThan(side*(center.x-hip.x),0.18,name)
              }
              tracks[tip,default:[]].append(inverse * center)
            }
          }
        }
        for ratios in relativeCurls.values {
          let low = try XCTUnwrap(ratios.min()), high = try XCTUnwrap(ratios.max())
          XCTAssertGreaterThan(high-low,0.05,name)
        }
        var spans = [Float]()
        for tip in tips {
          let track = try XCTUnwrap(tracks[tip])
          let span = try XCTUnwrap((0..<8).map { simd_distance(track[$0],track[$0+8]) }.max())
          XCTAssertGreaterThan(span,0.0015,"\(name) digit \(tip)")
          XCTAssertLessThan(span,0.022,"\(name) digit \(tip)")
          XCTAssertLessThan(simd_distance(track[0],track[16]),0.00001)
          for (a,b) in zip(track,track.dropFirst()) { XCTAssertLessThan(simd_distance(a,b),0.005) }
          spans.append(span*1000)
        }
        print("Fitted fingertip travel mm",name,"stride weight",weight,spans)
      }
    }
  }

  func testStrideGathersDigitsWithoutChangingTheInteractionGrip() throws {
    let cast = try standardCast()
    for name in ["kavya","idris"] {
      let motion = try XCTUnwrap(cast.actors[name]).motion
      let rig = motion.skeleton
      let idle = try XCTUnwrap(motion.pose(input:.init()))
      for (wrist,first) in [(9,22),(13,37)] {
        let index = first+5, little = first+14
        let grip = try XCTUnwrap(motion.closing(idle,wrist:wrist))
        let wheel = try XCTUnwrap(motion.steeringPose(.init(seat:1)))
        // Reference local joint angles in the approved b024938 full grip.
        // Matching two callers alone would miss a shared change in hand shape.
        let bends: [Float] = [0.583,0.781,0.429]
        for offset in 0..<15 {
          let i = first+offset
          let reference = simd_quatf(vector:rig.restPose.locals[i].rotationXYZW)
          let current = simd_quatf(vector:grip.locals[i].rotationXYZW)
          let expected = bends[offset%3] * (offset<3 ? Float(0.6) : 1)
          XCTAssertEqual((reference.inverse*current).angle,expected,accuracy:0.0001)
          XCTAssertEqual(wheel.locals[i],grip.locals[i])
        }
        let relaxed = try XCTUnwrap(rig.globalMatrices(for:idle))
        let span = simd_distance(relaxed[index].columns.3,relaxed[little].columns.3)
        var widest: Float = 0
        for frame in 0..<24 {
          let run = try XCTUnwrap(motion.pose(input:.init(cycle:Float(frame)/24,weight:1,gait:1)))
          let g = try XCTUnwrap(rig.globalMatrices(for:run))
          let distance = simd_distance(g[index].columns.3,g[little].columns.3)
          widest = max(widest,distance)
          XCTAssertGreaterThan(distance,0.042,name)
          let closed = try XCTUnwrap(motion.closing(run,wrist:wrist))
          for i in first..<(first+15) { XCTAssertEqual(closed.locals[i],grip.locals[i]) }
        }
        print("Digit span",name,wrist,span,widest)
        XCTAssertLessThan(widest,span-0.004,name)
      }
    }
  }

  func testElbowFalloffAndScalpCoverageUseLocalSurfaces() throws {
    let cast = try standardCast()
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let lead = try XCTUnwrap(actor.motion.lead)
      let original = actor.parts.map { $0.binding }
      let garment = try XCTUnwrap(CompactGarment.dressed(original,highSockets:name=="idris"))
      let fitted = try XCTUnwrap(lead.refit(garment.bindings))
      let groom = try XCTUnwrap(CompactGroom(fitted))
      XCTAssertGreaterThan(groom.undercoat.count,40)
      for (p,value) in groom.undercoat {
        XCTAssertTrue(value > 0 && value <= 1)
        if let distance = groom.hairline.distance(at:p) { XCTAssertGreaterThan(distance,0.001) }
        // The measured eye openings and brow ribbons must remain clear.
        let y: Float = name=="idris" ? 1.662 : 1.551
        XCTAssertFalse(abs(p.x)<0.056 && p.z>0.107 && p.y<y+0.030)
        let earTop: Float = name=="idris" ? 1.695 : 1.577
        XCTAssertFalse(abs(p.x)>0.078 && (0.015...0.071).contains(p.z) && p.y<earTop)
      }
      var left = 0, right = 0
      for binding in fitted {
        for (i,v) in binding.mesh.vertices.enumerated() {
          guard let r = lead.elbowRadius(v.position,influence:binding.influences[i]) else { continue }
          XCTAssertLessThan(simd_length(r),0.095)
          XCTAssertTrue((0.96...1.31).contains(v.position.y))
          if v.position.x>0 { left += 1 } else { right += 1 }
        }
      }
      XCTAssertGreaterThan(min(left,right),20,name)
    }
  }

  func testAlternateHeroKeepsItsOwnRigAndOutfit() throws {
    let hero = try XCTUnwrap(try cast(hero:true).actors["kavya"])
    XCTAssertNil(hero.motion.lead)
    let rest = try XCTUnwrap(hero.motion.pose(input:.init()))
    let later = try XCTUnwrap(hero.motion.pose(input:.init(idlePhase:0.38)))
    XCTAssertEqual(rest.locals.dropFirst(22),later.locals.dropFirst(22))
    XCTAssertNil(RegionalLead.kavya.refit(hero.parts.map { $0.binding }))
  }

  func testJumpHandsReleaseAcrossTheRealLandingInsteadOfPopping() throws {
    let motion = try XCTUnwrap(try standardCast().actors["kavya"]).motion
    var player = QuarterSession(try DistrictLayout.loadRegion())
    player.scene.player.position = [-1,34]
    let rest = try XCTUnwrap(motion.pose(input:.init()))
    var previous = rest
    var tookOff = false, landed = false, recovering = false
    player.input.key(49,pressed:true)
    for _ in 0..<100 {
      player.advance(StreetSimulation.fixedStep)
      let jump = player.legPosePhase
      tookOff = tookOff || jump > 0
      landed = landed || jump < 0
      let contact = player.landingHandWeight
      recovering = recovering || (contact > 0 && contact < 1)
      let current = try XCTUnwrap(motion.pose(input:.init(jump:jump,landingHandWeight:contact)))
      for joint in 22..<52 {
        let before = simd_quatf(vector:previous.locals[joint].rotationXYZW)
        let after = simd_quatf(vector:current.locals[joint].rotationXYZW)
        XCTAssertLessThan((before.inverse*after).angle,0.10,"jump \(jump) finger \(joint)")
      }
      previous = current
    }
    XCTAssertTrue(tookOff && landed && recovering)
    XCTAssertEqual(player.landingHandWeight,0)
    XCTAssertEqual(previous.locals.dropFirst(22),rest.locals.dropFirst(22))
  }

  func testShirtEdgesAreEasedWithoutChangingTheSkinSeamOrFoldingFaces() throws {
    let cast = try standardCast()
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let original = actor.parts.map { $0.binding }
      let garment = try XCTUnwrap(CompactGarment.dressed(original,highSockets:name == "idris"))
      let lead = try XCTUnwrap(actor.motion.lead)
      let fitted = try XCTUnwrap(lead.refit(garment.bindings))
      var lower = 0, upper = 0
      for (i,part) in fitted.enumerated() {
        let mesh = part.mesh, before = original[i].mesh
        for sub in mesh.submeshes where sub.material.rawValue == 3 {
          for raw in Set(mesh.indices[sub.indexRange]) {
            let j = Int(raw), v = mesh.vertices[j], p = before.vertices[j].position
            if garment.trim[v.position] == 0 { XCTAssertEqual(v.position,garment.bindings[i].mesh.vertices[j].position) }
            // These outside front samples are separate from the rolled inner
            // folds. Neither arm fitting nor garment ease changes their height.
            guard abs(p.x)<0.105, p.z>0.125, abs(v.position.y-p.y)>0.001 else { continue }
            if p.y < 0.95 { lower += 1 }
            if p.y > 1.25 && garment.trim[v.position] != nil { upper += 1 }
          }
          for k in stride(from:sub.indexRange.lowerBound,to:sub.indexRange.upperBound,by:3) {
            let ids = mesh.indices[k..<(k+3)].map(Int.init)
            func area(_ m:SceneMesh) -> V3 {
              let p = ids.map { m.vertices[$0].position }
              return simd_cross(p[1]-p[0],p[2]-p[0])
            }
            let old = area(garment.bindings[i].mesh)
            XCTAssertGreaterThan(simd_dot(old,area(mesh)),0.1*simd_length_squared(old))
          }
        }
      }
      XCTAssertGreaterThan(lower,0,name)
      XCTAssertGreaterThan(upper,0,name)
    }
  }

  func testOnlyStandardLeadsUseTheFittedProfile() throws {
    let cast = try standardCast()
    XCTAssertEqual(RegionalLead.kavya.age,25)
    XCTAssertEqual(RegionalLead.idris.age,25)
    XCTAssertEqual(QuarterAdult.kavya.name,RegionalLead.kavya.rawValue)
    XCTAssertEqual(RegionalResident.roster.first?.name,RegionalLead.idris.rawValue)
    for (name,actor) in cast.actors {
      let expected = RegionalLead.allCases.first { $0.rawValue.lowercased()==name }
      XCTAssertEqual(actor.motion.lead,expected)
      guard let lead=expected else { continue }
      let original=try XCTUnwrap(CompactGarment.dressed(actor.parts.map { $0.binding },highSockets:lead == .idris)).bindings
      let fitted=try XCTUnwrap(lead.refit(original))
      var changes = Set<UInt16>()
      for (old,new) in zip(original,fitted) {
        XCTAssertEqual(old.influences,new.influences)
        XCTAssertEqual(old.mesh.indices,new.mesh.indices)
        for sub in old.mesh.submeshes {
          for idx in Set(old.mesh.indices[sub.indexRange]) {
            let a=old.mesh.vertices[Int(idx)], b=new.mesh.vertices[Int(idx)]
            guard a.position != b.position else { continue }
            changes.insert(sub.material.rawValue)
            XCTAssertEqual(a.uv,b.uv)
            XCTAssertEqual(simd_length(b.normal),1,accuracy:0.0001)
            if sub.material.rawValue == 3 && a.position.y < 0.96 {
              XCTAssertLessThan(simd_distance(a.position,b.position),0.022)
            }
          }
        }
      }
      XCTAssertEqual(changes,Set([0,3,4]))
    }
  }

  func testRelaxedHandsStayOutsideDressedHips() throws {
    let cast=try standardCast()
    for name in ["kavya","idris"] {
      let motion=try XCTUnwrap(cast.actors[name]).motion
      let rig=motion.skeleton
      for i in 0..<24 {
        let t=Float(i)/24
        for weight:Float in [0,0.08,0.16,0.30] {
          let input=RegionalSkeletalMotion.Input(cycle:t,weight:weight,idlePhase:t)
          let pose=try XCTUnwrap(motion.pose(input:input))
          let m=try XCTUnwrap(rig.globalMatrices(for:pose))
          for (tip,sign) in [(9,Float(1)),(13,Float(-1))] {
            let wrist=m[tip].columns.3-m[1].columns.3
            if abs(wrist.z)<0.125 {
              XCTAssertGreaterThan(sign*wrist.x,0.248,name)
            }
            for j in [tip-1,tip] {
              XCTAssertEqual(simd_distance(m[j].columns.3,m[j-1].columns.3),
                             simd_length(rig.joints[j].restLocal.translation),accuracy:0.0001)
            }
          }
        }
      }
    }
  }

  func testLeadHandsRelaxProgressivelyAndKeepClearanceThroughLanding() throws {
    let cast = try standardCast()
    for name in ["kavya","idris"] {
      let motion = try XCTUnwrap(cast.actors[name]).motion
      let rig = motion.skeleton
      let relaxed = try XCTUnwrap(motion.pose(input:.init()))
      let standing = try XCTUnwrap(rig.globalMatrices(for:relaxed))
      let touchdown = try XCTUnwrap(motion.pose(input:.init(jump:1)))
      let landed = try XCTUnwrap(rig.globalMatrices(for:touchdown))
      for (tip,first) in [(9,22),(13,37)] {
        // The last jump sample has returned to the standing clip. The wrists
        // should not pop back out of the hips on the next simulation tick.
        XCTAssertLessThan(simd_distance(landed[tip].columns.3,standing[tip].columns.3),0.012,name)
        func bend(_ i:Int) -> Float {
          let initial = simd_quatf(vector:rig.joints[i].restLocal.rotationXYZW)
          return (initial.inverse * simd_quatf(vector:relaxed.locals[i].rotationXYZW)).angle
        }
        let curls = (1...4).map { bend(first+$0*3+1) }
        for (a,b) in zip(curls,curls.dropFirst()) {
          XCTAssertGreaterThan(b,a+0.01)
        }
        XCTAssertGreaterThan(curls[3],0.44)
        XCTAssertLessThan(curls[3],0.55)
      }
    }
  }

  static func states() -> [(String,RegionalSkeletalMotion.Input)] {
    var list = [(String,RegionalSkeletalMotion.Input)]()
    for i in 0..<24 {
      let t = Float(i)/24
      list.append(("idle",.init(idlePhase:t)))
      list.append(("start",.init(cycle:t,weight:t)))
      list.append(("walk",.init(cycle:t,weight:1)))
      list.append(("run",.init(cycle:t,weight:1,gait:1)))
      list.append(("sprint",.init(cycle:t,weight:1,gait:2)))
      list.append(("turn",.init(cycle:t,weight:0.4,turn:1,bodyAngles:[0.2,0.1,0.05,0])))
      list.append(("low",.init(cycle:t,weight:1,crouch:1)))
      list.append(("wave",.init(gesture:t)))
      list.append(("jump",.init(cycle:t,jump:t)))
      list.append(("recover",.init(cycle:t,jump:-t)))
      let impact = min(t/0.25,(1-t)/0.75)
      list.append(("impact",.init(jump:-impact,landingHandWeight:simd_smoothstep(0,0.75,1-t))))
    }
    return list
  }

  // Local-only geometry for independent BVH checks in Blender.
  func testLeadPoseReview() throws {
    guard let path = ProcessInfo.processInfo.environment["MR_LEAD_REVIEW"] else {
      throw XCTSkip("Private lead review only")
    }
    let cast = try standardCast()
    func cols(_ m:simd_float4x4) -> [[Float]] {
      (0..<4).map { i in [m[i].x,m[i].y,m[i].z,m[i].w] }
    }
    for name in ["kavya","idris"] {
      let actor = try XCTUnwrap(cast.actors[name])
      let motion = actor.motion, rig = motion.skeleton
      let dressed = try XCTUnwrap(CompactGarment.dressed(actor.parts.map { $0.binding },highSockets:name=="idris"))
      let bindings = try XCTUnwrap(motion.lead?.refit(dressed.bindings))
      var parts = [[String:Any]]()
      for part in bindings {
        let mesh = part.mesh
        let points = mesh.vertices.map { [$0.position.x,$0.position.y,$0.position.z,$0.uv.x,$0.uv.y] }
        let bones = part.influences.map { w in (0..<4).map { Int(w.jointIndices[$0]) } }
        let weights = part.influences.map { w in (0..<4).map { w.weights[$0] } }
        var indices = [String:[Int]]()
        for sub in mesh.submeshes { indices[String(sub.material.rawValue)] = mesh.indices[sub.indexRange].map(Int.init) }
        var radii = [String:[Float]]()
        for sub in mesh.submeshes where sub.material.rawValue == 0 || sub.material.rawValue == 3 {
          for raw in Set(mesh.indices[sub.indexRange]) {
            let i = Int(raw)
            if let r = motion.lead?.elbowRadius(mesh.vertices[i].position,influence:part.influences[i]) {
              radii[String(i)] = [r.x,r.y,r.z]
            }
          }
        }
        parts.append(["vertices":points,"indices":indices,"bones":bones,"weights":weights,"elbows":radii])
      }
      let rest = try XCTUnwrap(rig.globalMatrices(for:rig.restPose))
      var poses = [[String:Any]]()
      for (tag,state) in Self.states() {
        let palette = try XCTUnwrap(motion.palette(input:state))
        poses.append(["tag":tag,"m":palette.map(cols)])
      }
      let payload:[String:Any] = ["parts":parts,"poses":poses,"rest":rest.map(cols),
        "parents":rig.joints.map { $0.parentIndex ?? -1 },"names":RegionalSkinnedCast.jointNames]
      try JSONSerialization.data(withJSONObject:payload).write(to:URL(fileURLWithPath:path).appendingPathComponent(name+".json"),options:.withoutOverwriting)
    }
  }
}
