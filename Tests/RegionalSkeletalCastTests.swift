import AegisAssets
import AegisCore
import MonsoonAssets
import MonsoonWorld
import Metal
import XCTest
import simd
@testable import MonsoonApplication

final class RegionalSkeletalCastTests: XCTestCase {
  func testIsolatedHighFidelityHeroPreservesStandardCastAndHeadDetails() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motionURL = try DistrictDecoration.quarterResource("RegionalMotion", extension: "json")
    let standard = try RegionalSkinnedCast(directory:directory,motionURL:motionURL)
    let upgraded = try RegionalSkinnedCast(directory:directory,motionURL:motionURL,useHighFidelityHero:true)
    XCTAssertEqual(Set(upgraded.actors.keys),RegionalSkinnedCast.identities)
    for name in RegionalSkinnedCast.identities where name != "kavya" {
      let a = try XCTUnwrap(standard.actors[name]), b = try XCTUnwrap(upgraded.actors[name])
      XCTAssertEqual(a.parts.count,b.parts.count,name)
      for (old,new) in zip(a.parts,b.parts) {
        XCTAssertEqual(old.binding.mesh,new.binding.mesh,name)
        XCTAssertEqual(old.binding.skeleton.joints,new.binding.skeleton.joints,name)
        XCTAssertEqual(old.binding.influences,new.binding.influences,name)
      }
    }
    let before = try XCTUnwrap(standard.actors["kavya"])
    let hero = try XCTUnwrap(upgraded.actors["kavya"])
    let rig = try XCTUnwrap(hero.parts.first?.binding.skeleton)
    XCTAssertEqual(rig.joints.count,52)
    func triangles(_ actor: RegionalSkinnedCast.Actor,_ material: UInt16) -> Int {
      actor.parts.reduce(0) { total, part in
        total + part.binding.mesh.submeshes.filter { $0.material.rawValue == material }.reduce(0) { $0 + $1.indexRange.count/3 }
      }
    }
    XCTAssertGreaterThan(triangles(hero,1),triangles(before,1))
    XCTAssertEqual(triangles(hero,1),7408)
    XCTAssertEqual(triangles(hero,6),1056)
    XCTAssertEqual(triangles(hero,7),1056)
    XCTAssertGreaterThan(triangles(hero,8),triangles(before,8))
    for part in hero.parts {
      let mesh = part.binding.mesh
      for sub in mesh.submeshes where [UInt16(6),7].contains(sub.material.rawValue) {
        for index in Set(mesh.indices[sub.indexRange]) {
          let p = mesh.vertices[Int(index)].position
          XCTAssertTrue((1.49...1.60).contains(p.y),"Optical geometry outside anatomical eye region")
          XCTAssertTrue((0.01...0.065).contains(abs(p.x)),"Optical geometry outside eye sockets")
        }
      }
    }
    let source = try XCTUnwrap(MipmappedRGBA8Source(edge:2048,maximumMipBytes:24*1024*1024))
    let data = try source.readBase(from:DistrictDecoration.quarterResource("regional-kavya-hero-head-base",extension:"rgba"))
    XCTAssertEqual(data.count,2048*2048*4)
  }
  @MainActor func testDigitalHumanEyeFitPreservesPigmentAndFiniteNormals() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let motion = try DistrictDecoration.quarterResource("RegionalMotion",extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:motion)
    let hero = try RegionalSkinnedCast(directory:directory,motionURL:motion,useHighFidelityHero:true)
    var actors = cast.actors
    actors["hero"] = try XCTUnwrap(hero.actors["kavya"])
    for (name,actor) in actors {
      let eyes = QuarterPlayRenderer.fittedEyes(actor)
      let fit = try XCTUnwrap(QuarterPlayRenderer.PortraitFit(eyes:eyes,skin:actor.skin,
        hero:name == "hero"),name)
      for side: Float in [-1,1] {
        let center = fit.anatomy.eye(for:side)
        let point = SceneMesh.Vertex(position:center + SIMD3(0,0,0.0115) - fit.shift,normal:[0,0,1])
        let iris = try XCTUnwrap(fit.vertex(point,iris:true))
        let globe = try XCTUnwrap(fit.vertex(point,iris:false))
        for yaw: Float in [-0.16,0,0.16] {
          let turn = simd_quatf(angle:yaw,axis:[0,1,0])
          let depth = simd_length(turn.act(iris.position-center)) - simd_length(turn.act(globe.position-center))
          XCTAssertEqual(depth,0.00012,accuracy:0.000001)
        }
      }
      var surfaces = Set<UInt16>()
      for part in actor.parts {
        let mesh = part.binding.mesh
        for sub in mesh.submeshes where [6,7].contains(sub.material.rawValue) {
          surfaces.insert(sub.material.rawValue)
          for index in Set(mesh.indices[sub.indexRange]) {
            let source = mesh.vertices[Int(index)]
            let result = try XCTUnwrap(fit.vertex(source,iris:sub.material.rawValue == 7))
            XCTAssertEqual(result.uv,source.uv)
            XCTAssertEqual(simd_length(result.normal),1,accuracy:0.0001)
            let radius = simd_distance(result.position,fit.anatomy.eye(for:result.position.x))
            XCTAssertTrue((0.011...0.013).contains(radius),name)
          }
        }
      }
      XCTAssertEqual(surfaces,[6,7],name)
    }
  }

  func testAllTwelveRigsAndCapturedLocomotionAreAdmitted() throws {
    guard RegionalSkinnedCast.enabled else { throw XCTSkip("Legacy comparison selected") }
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("Optional fitted character packs not installed") }
    XCTAssertEqual(Set(cast.actors.keys),RegionalSkinnedCast.identities)
    let skeletons = cast.actors.values.compactMap{$0.parts.first?.binding.skeleton.id}
    XCTAssertEqual(Set(skeletons).count,12)
    for (name,actor) in cast.actors {
      let rig = actor.motion.skeleton
      XCTAssertTrue(RegionalSkinnedCast.supportedJointCount(rig.joints.count),name)
      XCTAssertNotNil(actor.motion.clips["walk"],name)
      XCTAssertNotNil(actor.motion.clips["run"],name)
      XCTAssertNotNil(actor.motion.clips["sprint"],name)
      XCTAssertNotNil(actor.motion.clips["idle"],name)
      let rest = try XCTUnwrap(rig.globalMatrices(for:rig.restPose),name)
      let bindHeight = try XCTUnwrap(rest.map{$0.columns.3.y}.max()) * 1.10
      var validatedDistal = 0
      XCTAssertGreaterThan(actor.motion.cycleDistance(),0.75,name)
      XCTAssertLessThan(actor.motion.cycleDistance(),2,name)
      // Exactly one fitted body for all parts; clothes and shoes are distinct
      // material groups and have actual per-vertex bones.
      let ids = Set(actor.parts.flatMap{$0.binding.mesh.submeshes.map{$0.material.rawValue}})
      XCTAssertTrue(ids.isSuperset(of:[0,1,3,4,5]),name)
      for part in actor.parts {
        XCTAssertEqual(part.binding.skeleton.joints,rig.joints,name)
        XCTAssertEqual(part.binding.influences.count,part.binding.mesh.vertices.count,name)
        // A-pose fingers hang below the waist. Trousers must never include
        // hand-dominant patches, even if their height overlaps the pelvis.
        let mesh = part.binding.mesh
        for sub in mesh.submeshes where sub.material.rawValue == 0 {
          for index in Set(mesh.indices[sub.indexRange]) {
            let i = Int(index)
            let p = mesh.vertices[i].position
            let hand = p.x >= 0 ? 9 : 13
            let wrist = rest[hand].columns.3
            guard abs(p.x) >= abs(wrist.x)*0.84,
                  p.y >= wrist.y-bindHeight*0.18, p.y <= wrist.y+bindHeight*0.025 else { continue }
            let influence = part.binding.influences[i]
            for lane in 0..<4 where influence.weights[lane] > 0.0001 {
              let joint=Int(influence.jointIndices[lane])
              let firstDigit=hand==9 ? 22 : 37
              XCTAssertTrue([hand-1,hand].contains(joint) || (firstDigit..<(firstDigit+15)).contains(joint),
                            "\(name) fingertip incorrectly bound to another body region")
            }
            validatedDistal += 1
          }
        }
        for sub in mesh.submeshes where sub.material.rawValue == 4 {
          for index in Set(mesh.indices[sub.indexRange]) {
            let influence = part.binding.influences[Int(index)]
            let armWeight = (0..<4).reduce(Float.zero) { total,lane in
              total + ((6...13).contains(Int(influence.jointIndices[lane])) || influence.jointIndices[lane]>=22 ? influence.weights[lane] : 0)
            }
            XCTAssertLessThan(armWeight,0.50,"\(name) trousers bound to an arm")
          }
        }
      }
      XCTAssertGreaterThan(validatedDistal,100,name)
      for pace: Float in [0,1,2] {
        var previous: [simd_float4x4]?
        var moving = false
        for sample in 0..<12 {
          let p = try XCTUnwrap(actor.motion.palette(input:.init(cycle:Float(sample)/12,
                    weight:1,gait:pace,idlePhase:Float(sample)/12,model:matrix_identity_float4x4)),name)
          XCTAssertEqual(p.count,rig.joints.count,name)
          for matrix in p {
            for column in 0..<4 { XCTAssertTrue((0..<4).allSatisfy{matrix[column][$0].isFinite},name) }
          }
          if let before = previous { moving = moving || simd_distance(p[16].columns.3,before[16].columns.3)>0.001 }
          previous = p
        }
        XCTAssertTrue(moving,"\(name) pace \(pace) must drive the rig")
      }
    }
  }

  func testRigBoundsIncludeJointBlendsWindAndOffCameraCasters() throws {
    let identity = matrix_identity_float4x4
    var shifted = identity
    shifted.columns.0.x = 2
    shifted.columns.3.x = 8
    let bounds = try XCTUnwrap(RegionalSkeletalMotion.drawBounds(radius:1,palette:[identity,shifted],
      model:identity,wind:[-2,1]))
    XCTAssertLessThanOrEqual(bounds.minimum.x,-1.14)
    XCTAssertGreaterThanOrEqual(bounds.maximum.x,10.14)
    XCTAssertFalse(bounds.outside(identity))
    let remote = try XCTUnwrap(RegionalSkeletalMotion.drawBounds(radius:1,palette:[shifted],
      model:identity,wind:.zero))
    XCTAssertTrue(remote.outside(identity))
    XCTAssertFalse(remote.outside(shifted.inverse))
    shifted.columns.2.x = .nan
    XCTAssertNil(RegionalSkeletalMotion.drawBounds(radius:1,palette:[shifted],model:identity,wind:.zero))
  }

  func testArticulatedHandsPreserveFittedDigitLengthsAndChangePose() throws {
    guard RegionalSkinnedCast.enabled else {throw XCTSkip("Legacy comparison selected")}
    guard let cast=try RegionalSkinnedCast.load() else {throw XCTSkip("Optional fitted cast")}
    var articulated=0
    for actor in cast.actors.values where actor.motion.skeleton.joints.count==52 {
      articulated+=1
      let motion=actor.motion,rig=motion.skeleton
      let rest=try XCTUnwrap(rig.globalMatrices(for:rig.restPose))
      let idle=try XCTUnwrap(motion.pose(input:.init()))
      let stopped=try XCTUnwrap(motion.pose(input:.init(cycle:0.53,weight:0,gait:1)))
      XCTAssertEqual(idle.locals.dropFirst(22),stopped.locals.dropFirst(22))
      let settle = try XCTUnwrap(motion.pose(input:.init(idlePhase:0.38)))
      let loop = try XCTUnwrap(motion.pose(input:.init(idlePhase:1)))
      XCTAssertEqual(idle.locals.dropFirst(22),loop.locals.dropFirst(22))
      for thumb in [22,37] {
        XCTAssertEqual(idle.locals[thumb..<(thumb+3)],settle.locals[thumb..<(thumb+3)])
        for tip in stride(from:thumb+5,through:thumb+14,by:3) {
          XCTAssertNotEqual(idle.locals[tip].rotationXYZW,settle.locals[tip].rotationXYZW)
        }
      }
      let step=try XCTUnwrap(motion.pose(input:.init(cycle:0.25,weight:1)))
      let opposite=try XCTUnwrap(motion.pose(input:.init(cycle:0.75,weight:1)))
      XCTAssertNotEqual(step.locals[23].rotationXYZW,opposite.locals[23].rotationXYZW)
      let run=try XCTUnwrap(motion.pose(input:.init(cycle:0.35,weight:1,gait:1)))
      let m=try XCTUnwrap(rig.globalMatrices(for:run))
      var used=Set<Int>()
      for part in actor.parts {
        for influence in part.binding.influences {
          for i in 0..<4 where influence.weights[i]>0.1 && influence.jointIndices[i]>=22 {
            used.insert(Int(influence.jointIndices[i]))
          }
        }
      }
      XCTAssertEqual(used,Set(22..<52))
      for i in 22..<52 {
        let parent=try XCTUnwrap(rig.joints[i].parentIndex)
        XCTAssertEqual(simd_distance(m[i].columns.3,m[parent].columns.3),
                       simd_distance(rest[i].columns.3,rest[parent].columns.3),accuracy:0.0001)
        XCTAssertNotEqual(idle.locals[i].rotationXYZW,run.locals[i].rotationXYZW)
      }
    }
    XCTAssertEqual(articulated,12)
  }

  func testPalmShapesReleaseForActionsAndReplayWithoutDrift() throws {
    let directory = try XCTUnwrap(DistrictDecoration.regionalCastDirectory)
    let url = try DistrictDecoration.quarterResource("RegionalMotion", extension:"json")
    let cast = try RegionalSkinnedCast(directory:directory,motionURL:url,useHighFidelityHero:true)
    XCTAssertEqual(cast.actors.count,12)
    for actor in cast.actors.values {
      let motion = actor.motion
      let rest = motion.skeleton.restPose
      guard rest.locals.count == 52 else {
        XCTFail("Expected the shipped articulated rig")
        continue
      }
      let stride = RegionalSkeletalMotion.Input(cycle:0.37,weight:0.83,gait:0.64)
      let active = try XCTUnwrap(motion.pose(input:stride))
      let half = try XCTUnwrap(motion.pose(input:.init(cycle:0.37,weight:0.83,gait:0.64,seat:0.5)))
      let actions: [RegionalSkeletalMotion.Input] = [
        .init(crouch:1), .init(squat:1), .init(jump:1), .init(seat:1), .init(gesture:1)
      ]
      for action in actions {
        let locked = try XCTUnwrap(motion.pose(input:action))
        XCTAssertEqual(locked.locals.dropFirst(22),rest.locals.dropFirst(22))
      }
      XCTAssertEqual(try XCTUnwrap(motion.pose(input:stride)).locals,active.locals)
      for i in 22..<52 {
        XCTAssertEqual(active.locals[i].translation,rest.locals[i].translation)
        XCTAssertEqual(half.locals[i].translation,rest.locals[i].translation)
        let base = simd_quatf(vector:rest.locals[i].rotationXYZW)
        let turn = base.inverse * simd_quatf(vector:active.locals[i].rotationXYZW)
        let fade = base.inverse * simd_quatf(vector:half.locals[i].rotationXYZW)
        if (i-22) % 3 == 0 {
          let link = rest.locals[i+1].translation
          let shift = turn.act(link) - link
          XCTAssertGreaterThan(shift.x * (i < 37 ? -1 : 1),0)
        }
        XCTAssertGreaterThan(turn.angle,0.05)
        XCTAssertLessThan(turn.angle,0.85)
        XCTAssertEqual(fade.angle,turn.angle * 0.5,accuracy:0.0001)
      }
    }
  }

  func testHigherFidelitySkinAndEyeMapsAreExactSized() throws {
    guard RegionalSkinnedCast.enabled,try RegionalSkinnedCast.load() != nil else {
      throw XCTSkip("Optional fitted cast")
    }
    for donor in ["kavya","idris"] {
      for region in ["head","body"] {
        for channel in ["base","normal","roughness"] {
          let name="regional-"+donor+"-skin-"+region+"-"+channel
          XCTAssertEqual(try DistrictDecoration.bundledQuarterRaster(name,size:1024).count,1024*1024*4)
        }
      }
    }
    XCTAssertEqual(try DistrictDecoration.bundledQuarterRaster("regional-eye-iris",size:128).count,128*128*4)
  }

  func testGaitArmLegCoordinationAndElbowTravel() throws {
    guard RegionalSkinnedCast.enabled, let cast = try RegionalSkinnedCast.load() else {
      throw XCTSkip("Regional cast unavailable")
    }
    for name in cast.actors.keys.sorted() {
      let motion = try XCTUnwrap(cast.actors[name]).motion
      for gait: Float in [0,0.5,1,2] {
        var maxWrist: Float = 0, wristSum: Float = 0
        var bend: Float = 0, arm = [Float](), leg = [Float]()
        var last = [SIMD4<Float>](), peak: Float = 0
        for i in 0...60 {
          let input = RegionalSkeletalMotion.Input(cycle:Float(i%60)/60,weight:1,gait:gait)
          let pose = try XCTUnwrap(motion.pose(input:input))
          let m = try XCTUnwrap(motion.skeleton.globalMatrices(for:pose))
          let root = m[1].inverse
          let joints = [8,9,12,13].map { root*m[$0].columns.3 }
          for (a,b) in zip(last,joints) { peak = max(peak,simd_distance(a,b)) }
          last = joints
          if i == 60 { break }
          for tip in [9,13] {
            let upper = simd_normalize(m[tip-1].columns.3-m[tip-2].columns.3)
            let lower = simd_normalize(m[tip].columns.3-m[tip-1].columns.3)
            let palm = simd_normalize(m[tip == 9 ? 28 : 43].columns.3-m[tip].columns.3)
            let wrist = acos(min(1,max(-1,simd_dot(lower,palm))))*180/Float.pi
            maxWrist = max(maxWrist,wrist)
            wristSum += wrist
            bend += acos(min(1,max(-1,simd_dot(upper,lower))))*180/Float.pi
          }
          arm.append((root*(m[9].columns.3-m[13].columns.3)).z)
          leg.append((root*(m[16].columns.3-m[20].columns.3)).z)
        }
        let a = arm.reduce(0,+)/60, b = leg.reduce(0,+)/60
        var xy: Float = 0, xx: Float = 0, yy: Float = 0
        for (x,y) in zip(arm,leg) { xy += (x-a)*(y-b); xx += (x-a)*(x-a); yy += (y-b)*(y-b) }
        let correlation = xy/sqrt(xx*yy)
        XCTAssertLessThan(correlation,-0.65,name)
        XCTAssertLessThan(peak,0.04,name)
        XCTAssertTrue((5...145).contains(bend/120),name)
        XCTAssertLessThan(maxWrist,22,name)
        // Check the walk-to-run blend separately. The pure run already
        // aligned the palm before the walking correction was introduced.
        if name == "idris" && gait == 0.5 { XCTAssertLessThan(maxWrist,16,name) }
        if gait == 0 { XCTAssertLessThan(bend/120,50,name) }
        if gait >= 1 { XCTAssertGreaterThan(bend/120,65,name) }
        print("Gait audit",name,gait,"flexion",bend/120,"correlation",correlation,"peak",peak,"wrist",wristSum/120,maxWrist)
      }
    }
  }

  func testRunWristClearanceImprovesFittedCastWithoutChangingBoneLength() throws {
    guard RegionalSkinnedCast.enabled else { throw XCTSkip("Legacy comparison selected") }
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("Optional fitted cast") }
    var improved=0
    for identity in ["kavya","idris","dev","mei"] {
      let actor=try XCTUnwrap(cast.actors[identity])
      let motion=actor.motion, rig=motion.skeleton
      let clip=try XCTUnwrap(motion.clips["run"])
      for sample in 0..<24 {
        let phase=Float(sample)/24
        let raw=try XCTUnwrap(clip.sample(at:Double(phase)*clip.durationSeconds,wrap:.loop))
        let corrected=try XCTUnwrap(motion.pose(input:.init(cycle:phase,weight:1,gait:1)))
        let before=try XCTUnwrap(rig.globalMatrices(for:raw))
        let after=try XCTUnwrap(rig.globalMatrices(for:corrected))
        for (tip,sign) in [(9,Float(1)),(13,Float(-1))] {
          let p=before[3].inverse*before[tip].columns.3
          let q=after[3].inverse*after[tip].columns.3
          if abs(p.z)<0.24 && p.y > -0.56 && p.y < 0.22 {
            XCTAssertGreaterThanOrEqual(sign*q.x,sign*p.x-0.002,identity)
            if sign*(q.x-p.x)>0.01 {improved+=1}
          }
          XCTAssertEqual(simd_distance(before[tip-1].columns.3,before[tip-2].columns.3),
                         simd_distance(after[tip-1].columns.3,after[tip-2].columns.3),accuracy:0.0001,identity)
          XCTAssertEqual(simd_distance(before[tip].columns.3,before[tip-1].columns.3),
                         simd_distance(after[tip].columns.3,after[tip-1].columns.3),accuracy:0.0001,identity)
        }
      }
    }
    XCTAssertGreaterThan(improved,0,"Expected actual captured wrist clearance corrections")
  }

  func testBlendedMotionPreservesFittedJointLengthsAcrossClipAndIKTransitions() throws {
    guard RegionalSkinnedCast.enabled else { throw XCTSkip("Legacy comparison selected") }
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("Optional fitted character packs not installed") }
    for identity in ["kavya","idris","elena","mahesh"] {
      let actor = try XCTUnwrap(cast.actors[identity])
      let rig = actor.motion.skeleton
      let rest = try XCTUnwrap(rig.globalMatrices(for:rig.restPose))
      for i in 0..<30 {
        let t = Float(i)/29
        let input = RegionalSkeletalMotion.Input(cycle:t,weight:t,gait:t*2,
          idlePhase:t,turn:i.isMultiple(of:3) ? 0.3 : 0,
          crouch:i.isMultiple(of:5) ? 0.3 : 0,
          jump:i.isMultiple(of:7) ? 0.4 : 0,squat:i.isMultiple(of:11) ? 0.3 : 0,
          seat:0,gesture:t*0.4,model:matrix_identity_float4x4)
        let pose = try XCTUnwrap(actor.motion.pose(input:input),identity)
        let matrices = try XCTUnwrap(rig.globalMatrices(for:pose),identity)
        for joint in rig.joints.indices {
          guard let parent = rig.joints[joint].parentIndex else {continue}
          let expected = simd_distance(rest[joint].columns.3,rest[parent].columns.3)
          let actual = simd_distance(matrices[joint].columns.3,matrices[parent].columns.3)
          XCTAssertEqual(actual,expected,accuracy:0.0005,"\(identity) joint \(joint)")
        }
      }
    }
  }

  func testShoeLandmarksDoNotDependOnMeshTraversalOrder() {
    let points: [SIMD3<Float>] = [[0.02,0,-0.05],[-0.02,0,-0.05],[0,0.01,-0.05],
      [0.02,0,0.13],[0.01,0,0.13],[0,0.04,0.2]]
    let expected: [SIMD3<Float>] = [[-0.02,0,-0.05],[0.01,0,0.13]]
    for i in points.indices {
      let rotated = Array(points[i...] + points[..<i])
      XCTAssertEqual(RegionalSkeletalMotion.soleOffsets(rotated, ankle:.zero), expected)
      XCTAssertEqual(RegionalSkeletalMotion.soleOffsets(Array(rotated.reversed()), ankle:.zero), expected)
    }
  }

  func testContactsFollowFittedShoesAndRejectIncompletePalettes() throws {
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("No fitted cast") }
    for actor in cast.actors.values {
      let m = actor.motion
      var palette = try XCTUnwrap(m.skeleton.skinningMatrices(for:m.skeleton.restPose))
      var model = matrix_identity_float4x4
      model.columns.3 = [2150,3,383,1]
      let feet = m.shoeContacts(palette,model:model)
      XCTAssertEqual(m.shoeContacts([],model:model)[0].w,0)
      for j in 0..<4 {
        XCTAssertEqual(feet[j].w,1,accuracy:0.001)
        XCTAssertEqual(feet[j].y,3,accuracy:0.12)
      }
      XCTAssertGreaterThan(simd_distance(feet[0],feet[1]),0.08)
      palette[17].columns.3.y += 0.13
      let rolled = m.shoeContacts(palette,model:model)
      XCTAssertEqual(rolled[0],feet[0])
      XCTAssertEqual(rolled[1].y-feet[1].y,0.13,accuracy:0.001)
      XCTAssertEqual(rolled[3],feet[3])
    }
  }

  func testDoubleSupportFitsBothAnklesAndRejectsSwing() throws {
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("No fitted cast") }
    for actor in cast.actors.values {
      let motion = actor.motion, rig = motion.skeleton
      let rest = rig.restPose
      let gaps: [Float] = [0.008,-0.004]
      let globals = try XCTUnwrap(rig.globalMatrices(for:rest))
      let stance = try XCTUnwrap(motion.doubleSupport(rest, gaps:gaps, matrices:globals))
      XCTAssertLessThanOrEqual(simd_length(stance.rootOffsetMetres),0.015)
      let after = try XCTUnwrap(rig.globalMatrices(for:stance.pose))
      for (leg,tip) in [16,20].enumerated() {
        let goal = globals[tip].columns.3 - SIMD4<Float>(0,gaps[leg],0,0)
        XCTAssertLessThanOrEqual(simd_distance(after[tip].columns.3,goal),0.002)
      }
      XCTAssertNil(motion.doubleSupport(rest,gaps:[0,0.08],matrices:globals))
      XCTAssertNil(motion.doubleSupport(rest,gaps:[.nan,0],matrices:globals))
      XCTAssertNil(motion.doubleSupport(rest,gaps:[0,0],matrices:globals))
    }
  }

  func testGroundedPlaybackUsesPairedStance() throws {
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("No fitted cast") }
    var paired = 0
    for actor in cast.actors.values {
      let motion = actor.motion
      for i in 0..<48 {
        var support: SkeletalBody.Stance?
        let pose = try XCTUnwrap(motion.pose(input:.init(cycle:Float(i)/48,weight:1,
          model:matrix_identity_float4x4), onDoubleSupport:{ support = $0 }))
        if let support {
          paired += 1
          let fitted = try XCTUnwrap(motion.skeleton.globalMatrices(for:support.pose))
          let final = try XCTUnwrap(motion.skeleton.globalMatrices(for:pose))
          for tip in [16,20] {
            XCTAssertEqual(fitted[tip].columns.3,final[tip].columns.3)
          }
        }
      }
    }
    print("Regional paired stance samples",paired)
    XCTAssertGreaterThan(paired,0)
  }

  func testGroundedStrideWrapAndReleaseIntoPivot() throws {
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("Optional fitted cast") }
    for actor in cast.actors.values {
      let motion = actor.motion
      var model = matrix_identity_float4x4
      model.columns.3.y = QuarterSession.floor(at:.zero)
      func joints(_ cycle:Float,_ amount:Float) throws -> [simd_float4x4] {
        let pose = try XCTUnwrap(motion.pose(input:.init(cycle:cycle,weight:amount,gait:0.5,
          turn:1-amount,model:model)))
        return try XCTUnwrap(motion.skeleton.globalMatrices(for:pose))
      }
      var last = try joints(-0.001,1)
      let wrapped = try joints(0.999,1)
      for i in [0,16,20] {
        XCTAssertLessThan(simd_distance(last[i].columns.3,wrapped[i].columns.3),0.0001)
      }
      for step in 0...40 {
        let t = Float(step)/40
        let current = try joints(t*0.15,1-t)
        for i in [0,16,20] {
          XCTAssertLessThan(simd_distance(last[i].columns.3,current[i].columns.3),0.08)
        }
        last = current
      }
      XCTAssertEqual(last,try joints(0.15,0))
    }
  }

  func testPlantedShoeTravelAndWeightTransfer() throws {
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("Optional fitted cast") }
    for gait: Float in [0,1,2] {
      var samples = 0
      var drift: Float = 0
      var peakHipStep: Float = 0
      var coreDrift: Float = 0, coreGap: Float = 0
      var coreSamples = 0
      var loaded = 0
      for actor in cast.actors.values {
        let motion = actor.motion
        let distance = motion.cycleDistance(gait:gait)
        var previous: simd_float4x4?
        var lastHip: SIMD3<Float>?
        for frame in 0...64 {
          let phase = Float(frame)/64
          var model = matrix_identity_float4x4
          model.columns.3 = [0,QuarterSession.floor(at:[0,phase*distance]),phase*distance,1]
          let input = RegionalSkeletalMotion.Input(cycle:phase,weight:1,gait:gait,model:model)
          let pose = try XCTUnwrap(motion.pose(input:input))
          let palette = try XCTUnwrap(motion.skeleton.skinningMatrices(for:pose))
          var shoes = motion.shoeContacts(palette,model:model)
          for i in 0..<4 { shoes[i].y -= QuarterSession.floor(at:[shoes[i].x,shoes[i].z]) }
          if let last = previous {
            // Same six mid-stance intervals per leg across all three clips.
            // Count them even if a shoe floats outside the near-ground band.
            if (6...11).contains(frame%32) {
              let foot = frame < 32 ? 0 : 2
              let step = shoes[foot]-last[foot]
              coreDrift += simd_length(SIMD2(step.x,step.z))
              coreGap += min(abs(shoes[foot].y),abs(shoes[foot+1].y))
              coreSamples += 1
            }
            for i in 0..<4 where abs(last[i].y)<0.012 && abs(shoes[i].y)<0.012 {
              let step = shoes[i]-last[i]
              drift += simd_length(SIMD2(step.x,step.z))
              samples += 1
            }
          }
          let hip = pose.locals[0].translation
          if let lastHip { peakHipStep = max(peakHipStep,simd_distance(hip,lastHip)) }
          if frame == 16 || frame == 48 {
            if (frame == 16 ? hip.x : -hip.x) > 0.006 { loaded += 1 }
          }
          lastHip = hip
          previous = shoes
        }
      }
      let meanMM = 1000*drift/Float(max(samples,1))
      print("Support motion",gait,samples,meanMM,"hip step",peakHipStep,"loaded",loaded)
      XCTAssertEqual(coreSamples,144)
      print("Mid-stance mm",gait,1000*coreDrift/Float(coreSamples),1000*coreGap/Float(coreSamples))
      XCTAssertLessThan(coreDrift/Float(coreSamples),0.002)
      XCTAssertLessThan(coreGap/Float(coreSamples),0.005)
      XCTAssertGreaterThan(samples,gait == 0 ? 650 : 340)
      XCTAssertLessThan(meanMM,gait == 0 ? 8 : 9)
      XCTAssertEqual(loaded,24)
      XCTAssertLessThan(peakHipStep,0.045)
    }
  }

  func testRetargetedWalkKeepsSupportShoesNearGround() throws {
    guard RegionalSkinnedCast.enabled else { throw XCTSkip("Legacy comparison selected") }
    guard let cast = try RegionalSkinnedCast.load() else { throw XCTSkip("Optional fitted character packs not installed") }
    var low:Float = 0
    var airborne:Float = 0
    var supportSamples = 0
    var longitudinal:Float = 0
    for identity in ["kavya","idris","elena","mahesh"] {
      let actor = try XCTUnwrap(cast.actors[identity])
      let distance = actor.motion.cycleDistance()
      struct ShoeVertex { let p:SIMD3<Float>; let influence:SkinBinding.Influences }
      var points = [[ShoeVertex]](repeating:[],count:2)
      for part in actor.parts {
        let mesh = part.binding.mesh
        let ids = Set(mesh.submeshes.filter{$0.material.rawValue==5}.flatMap{mesh.indices[$0.indexRange]})
        for id in ids.sorted() {
          let p = mesh.vertices[Int(id)].position
          if p.y < 0.035 {
            points[p.x >= 0 ? 0 : 1].append(.init(p:p,influence:part.binding.influences[Int(id)]))
          }
        }
      }
      XCTAssertTrue(points.allSatisfy{!$0.isEmpty})
      var previous: [SIMD3<Float>]?
      for i in 0...48 {
        let phase = Float(i)/48
        let palette = try XCTUnwrap(actor.motion.palette(input:.init(cycle:phase,weight:1,gait:0,
                                      idlePhase:0,model:matrix_identity_float4x4)))
        let contact = points.map { shoe -> SIMD3<Float> in
          let posed = shoe.map { v -> SIMD3<Float> in
            let j = v.influence.jointIndices, w = v.influence.weights
            var projected = SIMD4<Float>.zero
            for n in 0..<4 where w[n] > 0 { projected += palette[Int(j[n])]*SIMD4(v.p,1)*w[n] }
            return [projected.x,projected.y,projected.z+distance*phase]
          }
          let minimum = posed.map(\.y).min() ?? 0
          let contact = posed.filter{$0.y < minimum+0.015}
          return contact.reduce(.zero,+)/Float(max(1,contact.count))
        }
        let ground = contact.map(\.y).min() ?? 0
        low = min(low,ground)
        airborne = max(airborne,ground)
        if let before = previous {
          for (a,b) in zip(before,contact) where abs(a.y)<0.06 && abs(b.y)<0.06 {
            longitudinal += abs(b.z-a.z)
            supportSamples += 1
          }
        }
        previous = contact
      }
    }
    print("Skeletal walk | lowest sole-average \(low) m | highest support \(airborne) m | \(supportSamples) near-ground samples | longitudinal \(longitudinal) m")
    XCTAssertGreaterThan(supportSamples,80)
    XCTAssertGreaterThan(low,-0.045,"Sole should not sink through ground")
    XCTAssertLessThan(airborne,0.085,"Walk should retain near-ground support")
  }

  /// Matched views from the running game renderer, requested explicitly on the target Mac.
  @MainActor func testRenderRegionalCastVisualEvidence() throws {
    guard RegionalSkinnedCast.enabled,
          let path = ProcessInfo.processInfo.environment["MONSOON_CAST_EVIDENCE"] else {
      throw XCTSkip("Explicit bounded visual evidence run")
    }
    guard try RegionalSkinnedCast.load() != nil else { throw XCTSkip("Optional fitted character packs not installed") }
    let layout = try DistrictLayout.loadRegion()
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.quarterArt(),
      appearance:QuarterAppearance(),occluders:DistrictDecoration.roomAwningCameraOccluders(for:DistrictDecoration.roomAwning()))
    let export = try SmokeFrameExport(path:path)
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,width:1280,height:720,mipmapped:false)
    d.usage = .renderTarget; d.storageMode = .shared
    let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:d))
    @discardableResult func render(_ s:QuarterSession, _ point:SIMD2<Float>, _ heading:Float, _ name:String,
                distance:Float = 2.8, crouched:Bool = false, portrait:Bool = false, eyeHeight:Float = 1.534) throws -> [UInt32] {
      let forward = SIMD2<Float>(sin(heading),-cos(heading))
      let side = SIMD2<Float>(-forward.y,forward.x)
      let f = QuarterSession.floor(at:point)
      let aim = SIMD3<Float>(point.x,f+(portrait ? eyeHeight : (crouched ? 0.78 : 0.92)),point.y)
      let delta = forward*distance+side*distance*0.38
      let view = QuarterViewpoint(eye:aim+SIMD3(delta.x,portrait ? 0 : 0.29,delta.y),target:aim)
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      try renderer.encode(s,into:target,command:command,observation:view)
      command.commit();command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      XCTAssertGreaterThan(renderer.sampledRegionalActorCount,0)
      XCTAssertEqual(renderer.rejectedRegionalActorCount,0)
      var pixels=[UInt32](repeating:0,count:d.width*d.height)
      pixels.withUnsafeMutableBytes { bytes in
        target.getBytes(bytes.baseAddress!,bytesPerRow:d.width*4,
                        from:MTLRegionMake2D(0,0,d.width,d.height),mipmapLevel:0)
      }
      try export.write(pixels,width:d.width,height:d.height,name:name+".png")
      return pixels
    }
    if ProcessInfo.processInfo.environment["MONSOON_GAZE_EVIDENCE"] == "1" {
      var greeting = try IdrisPlaytestStart.session(layout)
      greeting.facing += 0.48
      greeting.input.key(14,pressed:true)
      for _ in 0..<4 { greeting.advance(StreetSimulation.fixedStep) }
      XCTAssertGreaterThan(greeting.greetingEyes.angles.x,0.04)
      let point = greeting.scene.player.position
      let heading = greeting.facing - 0.5
      let speaker = try render(greeting,point,heading,"speaker",distance:0.38,portrait:true)
      let speakingGaze = greeting.greetingEyes
      greeting.greetingEyes = GreetingEyes()
      let neutral = try render(greeting,point,heading,"neutral",distance:0.38,portrait:true)
      let changed = speaker.indices.filter { speaker[$0] != neutral[$0] }
      XCTAssertGreaterThan(changed.count,10,"The fitted eyes must visibly move")
      XCTAssertLessThan(changed.count,2000,"Only the iris regions should move")
      // At this fixed portrait distance the iris sweeps 25–31 pixels.
      // A moving sclera gradient instead repaints the 44–48 pixel aperture.
      func checkIrisSweep(_ pixels: [Int], file: StaticString = #filePath, line: UInt = #line) {
        let columns = pixels.map { $0 % d.width }
        for left in [true, false] {
          let eye = columns.filter { ($0 < d.width / 2) == left }
          guard let first = eye.min(), let last = eye.max() else {
            XCTFail("Missing gaze motion in one eye", file: file, line: line)
            continue
          }
          XCTAssertLessThanOrEqual(last - first + 1, 38, "Gaze repainted the eye corners", file: file, line: line)
        }
      }
      checkIrisSweep(changed)
      let columns = changed.map { $0 % d.width }
      let rows = changed.map { $0 / d.width }
      let span = (columns.max() ?? 0) - (columns.min() ?? 0)
      XCTAssertTrue((40...250).contains(span),"Both eyes must move in this close-up")
      // Check both eye regions in this fixed 1280 × 720 composition.
      for center in [565,720] {
        let count = changed.filter { abs($0 % d.width - center) < 48 && abs($0 / d.width - d.height/2) < 65 }.count
        XCTAssertGreaterThan(count,10)
      }
      XCTAssertLessThan((rows.max() ?? 0) - (rows.min() ?? 0),120)
      print("Greeting eyes | changed pixels \(changed.count) | span \(span)")
      let idris = try XCTUnwrap(greeting.regionalLife.local.first { $0.index == 0 })
      let height = RegionalResident.roster[0].eyeHeight
      let facing = idris.pose.heading - 0.36
      let reply = try render(greeting,idris.pose.position,facing,"reply",distance:0.38,portrait:true,eyeHeight:height)
      func luma(_ pixel: UInt32) -> Float {
        let red = Float((pixel >> 16) & 255), green = Float((pixel >> 8) & 255)
        return 0.2126*red + 0.7152*green + 0.0722*Float(pixel & 255)
      }
      // This fixed crop stays above both brows. A sharp sample across the
      // sky/ground horizon drew a hard shifting band across the forehead.
      if !RegionalAtlas.rebuilt && ProcessInfo.processInfo.environment["MR_REGIONAL_VISUALS"] != "0" {
        var contrast = [Float]()
        for y in 301..<348 {
          for x in 613..<686 {
            let i = y*d.width+x
            contrast.append(abs(luma(reply[i])-luma(reply[i+4])))
          }
        }
        contrast.sort()
        let p95 = contrast[contrast.count*95/100]
        XCTAssertLessThan(p95,4.5,"Direct environment edge in skin reflection")
        print("Idris forehead | horizontal contrast p95 \(p95)")
      }
      greeting.replyEyes = GreetingEyes()
      let rest = try render(greeting,idris.pose.position,facing,"rest",distance:0.38,portrait:true,eyeHeight:height)
      let difference = reply.indices.filter { reply[$0] != rest[$0] }
      checkIrisSweep(difference)
      XCTAssertGreaterThan(difference.count,10)
      XCTAssertLessThan(difference.count,2000)
      for center in [565,720] {
        XCTAssertGreaterThan(difference.filter { abs($0 % d.width - center) < 55 && abs($0 / d.width - d.height/2) < 105 }.count,10)
      }
      print("Reply eyes | changed pixels \(difference.count)")
      // Sample the same greeting camera just before and during closure.
      var blinking = greeting
      blinking.time = 2.34
      let openFrame = try render(blinking,point,heading,"blink-open",distance:0.38,portrait:true)
      for (clock, closure, label) in [(Float(2.3775),Float(0.5),"blink-half"),(2.415,1,"blink-closed")] {
        blinking.time = clock
        XCTAssertEqual(QuarterExpression.eyelid(at:clock),closure,accuracy:0.001)
        let frame = try render(blinking,point,heading,label,distance:0.38,portrait:true)
        if closure == 1 {
          var averted = blinking
          averted.greetingEyes = speakingGaze
          let hidden = try render(averted,point,heading,"blink-averted",distance:0.38,portrait:true)
          XCTAssertTrue(hidden == frame,"A closed lid must conceal iris motion")
        }
        for center in [563,713] {
          var changed = 0
          for row in 298...319 {
            for column in (center-21)...(center+21) {
              let index = row*d.width+column
              if abs(luma(frame[index])-luma(openFrame[index])) > 12 { changed += 1 }
            }
          }
          XCTAssertGreaterThan(changed,80,"Expected visible lid movement in both eyes")
        }
      }
      if !RegionalSkinnedCast.highFidelityHero {
        greeting.input.key(14,pressed:false)
        for _ in 0..<38 { greeting.advance(StreetSimulation.fixedStep) }
        XCTAssertGreaterThan(greeting.kavyaGreetingWeight,0.9)
        XCTAssertGreaterThan(greeting.idrisGreetingWeight,0.75)
        let next = try XCTUnwrap(greeting.regionalLife.local.first { $0.index == 0 })
        let smile = try render(greeting,point,heading,"greeting-smile",distance:0.38,portrait:true)
        if !RegionalAtlas.rebuilt && ProcessInfo.processInfo.environment["MR_REGIONAL_VISUALS"] != "0" {
          // Same jawline across the nod. Before fitting, 122 of these
          // 2,074 neighbours differed by more than 29 code values.
          var largest: Float = 0
          for y in 568..<602 {
            for x in 646..<707 {
              let i = y*d.width+x
              largest = max(largest,abs(luma(smile[i])-luma(smile[i-d.width])))
            }
          }
          XCTAssertLessThan(largest,29,"A silhouette normal lit the underside of the chin")
          print("Kavya jaw | peak vertical contrast \(largest)")
        }
        try render(greeting,next.pose.position,next.pose.heading-0.36,"return-smile",
                   distance:0.38,portrait:true,eyeHeight:height)
      }
    }
    var player=QuarterSession(layout)
    player.scene.player.position=[-1,34];player.yaw=0;player.facing=0
    try render(player,player.scene.player.position,player.facing,"01-player-idle")
    if ProcessInfo.processInfo.environment["MONSOON_STRIDE_EVIDENCE"] == "1" {
      // Follow the actual controller through walk, acceleration, run and stop.
      // Independent state keeps the standard checkpoint sequence unchanged.
      var stride = player
      stride.input.key(13,pressed:true)
      for frame in 0..<120 {
        if frame == 36 { stride.input.option = true }
        if frame == 100 { stride.input.clear() }
        for _ in 0..<2 { stride.advance(1/60) }
        try render(stride,stride.scene.player.position,stride.facing+0.55,
                   String(format:"stride-%03d",frame),distance:2.8)
      }
    }
    player.input.key(13,pressed:true)
    for _ in 0..<38 { player.advance(1/60) }
    try render(player,player.scene.player.position,player.facing,"02-player-walk")
    player.input.option=true
    for _ in 0..<45 { player.advance(1/60) }
    try render(player,player.scene.player.position,player.facing,"03-player-run")
    if player.photoCastEnabled {
      // Isolate the shirt's response. The groom also lags behind the
      // wind, so retain its early displacement in both images.
      var cloth = player
      let air = QuarterWeather()
      cloth.kavyaClimate = CastClimate()
      cloth.kavyaClimate.advance(weather:air,covered:false,dt:1/6,velocity:[6,0])
      let start = cloth.kavyaClimate
      let early = try render(cloth,cloth.scene.player.position,cloth.facing,"shirt-start",distance:1.3)
      cloth.kavyaClimate.advance(weather:air,covered:false,dt:1,velocity:[6,0])
      let settled = cloth.kavyaClimate
      cloth.kavyaClimate = CastClimate(windFrom:start,moistureFrom:start,clothFrom:settled)
      XCTAssertEqual(settled.rigUniforms,cloth.kavyaClimate.rigUniforms)
      XCTAssertEqual(start.uniforms,cloth.kavyaClimate.uniforms)
      XCTAssertGreaterThan(cloth.kavyaClimate.rigUniforms.w,start.rigUniforms.w)
      let late = try render(cloth,cloth.scene.player.position,cloth.facing,"shirt-settled",distance:1.3)
      let moved = early.indices.filter { early[$0] != late[$0] }.count
      XCTAssertGreaterThan(moved,100,"The fitted shirt must move on the rendered actor")
      print("Shirt response | changed pixels",moved)
    }
    player.input.clear();player.input.control=true;player.input.key(13,pressed:true)
    for _ in 0..<55 { player.advance(1/60) }
    try render(player,player.scene.player.position,player.facing,"04-player-crouch",crouched:true)
    var street=QuarterSession(layout)
    for _ in 0..<60 { street.advance(1/60) }
    let walker=try XCTUnwrap(street.walkers.first)
    try render(street,walker.position,walker.heading,"05-pedestrian")
    try render(street,street.dev.position,street.dev.heading,"06-dev-seat",crouched:true)
    if ProcessInfo.processInfo.environment["MONSOON_WEATHER_EVIDENCE"] == "1" {
      let quay = RegionalResident.roster[0].end
      var harbour = QuarterSession(layout)
      harbour.scene.player.position = quay + [0,-5]
      harbour.time = 17.5
      harbour.advance(1/60)
      try render(harbour,quay,0,"07-harbour-clear",distance:4)
      harbour.weather.advance(43)
      for _ in 0..<240 { harbour.advance(1/60) }
      XCTAssertNotNil(harbour.regionalLife.encounters[0].shelteredRouteTime)
      try render(harbour,quay,0,"08-harbour-storm",distance:4)
      harbour.daylightSeconds = 300
      try render(harbour,quay,0,"09-harbour-dusk",distance:4)
    }
  }

  @MainActor func testDefaultRegionalRendererActuallySamplesNewCast() throws {
    guard RegionalSkinnedCast.enabled else { throw XCTSkip("Legacy comparison selected") }
    guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Requires Metal") }
    guard try RegionalSkinnedCast.load() != nil else { throw XCTSkip("Optional fitted character packs not installed") }
    let layout = try DistrictLayout.loadRegion()
    let renderer = try QuarterPlayRenderer(layout:layout,art:DistrictDecoration.quarterArt(),
       appearance:QuarterAppearance(),occluders:DistrictDecoration.roomAwningCameraOccluders(for:DistrictDecoration.roomAwning()))
    var session = QuarterSession(layout)
    session.input.key(13,pressed:true)
    for _ in 0..<12 { session.advance(1/60) }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm_srgb,
      width:640,height:360,mipmapped:false)
    descriptor.usage = .renderTarget; descriptor.storageMode = .private
    let target = try XCTUnwrap(renderer.device.makeTexture(descriptor:descriptor))
    let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
    try renderer.encode(session,into:target,command:command)
    command.commit(); command.waitUntilCompleted()
    XCTAssertEqual(command.status,.completed)
    XCTAssertGreaterThanOrEqual(renderer.sampledRegionalActorCount,2)
    XCTAssertEqual(renderer.rejectedRegionalActorCount,0)
    XCTAssertTrue(RegionalSkinnedCast.supportedJointCount(renderer.sampledSkeletalJointCount))
  }
}
