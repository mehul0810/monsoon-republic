import AegisCore
import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class PhoneGripRenderingTests: XCTestCase {
  /// Samples the actual vertex path and tests hand triangles against the held
  /// screen, using the original right-hand skin weights to select triangles.
  func testRaisedPhoneHasVisibleScreenAndLimitedHandIntersection() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let source = try String(contentsOf:DistrictDecoration.quarterResource("Quarter",extension:"metal"),encoding:.utf8)
    let probe = """
    kernel void phoneProbe(device const Vtx *v [[buffer(0)]],constant Uniforms &u [[buffer(1)]],
      device const PackedPose *poses [[buffer(2)]],constant FootFit &fit [[buffer(3)]],
      device const uchar *weights [[buffer(4)]],constant PlayerJointUniform &joints [[buffer(5)]],
      device const float4 *greeting [[buffer(6)]],device const float4 *phone [[buffer(7)]],
      device float4 *out [[buffer(8)]],uint i [[thread_position_in_grid]]) {
      out[i]=float4(placed(i,v,u,poses,fit,weights,joints,greeting,phone,(device const SkeletalInfluence *)weights,fit.joints,poses,poses,poses,poses,poses).world,1.);
    }
    """
    let library = try device.makeLibrary(source:source+"\n"+probe,options:nil)
    let pipeline = try device.makeComputePipelineState(function:XCTUnwrap(library.makeFunction(name:"phoneProbe")))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let mesh = try DistrictDecoration.authoredMesh("kavya-photo")
    let count = mesh.vertices.count
    let poses = try Data(contentsOf:DistrictDecoration.quarterResource("kavya-photo",extension:"poses"))
    let skin = try XCTUnwrap(PhotoPhoneSkin.read(
      from:DistrictDecoration.quarterResource("kavya-photo",extension:"phone"),vertexCount:count))
    let contact = try XCTUnwrap(QuarterFootContact.read(
      from:DistrictDecoration.quarterResource("kavya-photo",extension:"feet"),vertices:count,hasSamples:true))
    let rig = try XCTUnwrap(QuarterLookRig(data:Data(contentsOf:DistrictDecoration.quarterResource("kavya-photo",extension:"look"))))
    var session = QuarterSession(try DistrictLayout.loadRegion(),phoneAvailable:true)
    session.input.key(35,pressed:true)
    for _ in 0..<84 { session.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThan(session.phonePoseWeight,0.98)
    var joints = PlayerJointUniform(session:session,lookRig:rig,seatedBlend:0,
                                    steering:DriverSteeringPose(frontWheelAngle:0))
    var fit = QuarterFootFit()
    func buffer(_ data: Data) throws -> any MTLBuffer {
      try data.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes:$0.baseAddress!,length:$0.count)) }
    }
    let poseBuffer = try buffer(Data(poses.dropFirst(16)))
    let legBuffer = try buffer(contact.weights)
    let actorSkin = try buffer(Data(skin.dropFirst(8)))
    let greeting = try buffer(Data(repeating:0,count:32+count*2))
    var u = PlayUniform()
    u.phase.x = session.time/3.4
    u.phase.y = session.gait/(2*Float.pi)
    u.phonePose.x = session.phonePoseWeight
    func place(_ vertices: [QuarterVertex], skin: any MTLBuffer, isProp: Bool) throws -> [SIMD3<Float>] {
      let input = try vertices.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes:$0.baseAddress!,length:$0.count)) }
      let output = try XCTUnwrap(device.makeBuffer(length:vertices.count*MemoryLayout<SIMD4<Float>>.stride,
                                                   options:.storageModeShared))
      let command = try XCTUnwrap(queue.makeCommandBuffer())
      let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
      u.phase.z = isProp ? 0 : Float(count)
      u.phonePose.y = isProp ? 1 : 0
      encoder.setComputePipelineState(pipeline)
      encoder.setBuffer(input,offset:0,index:0)
      encoder.setBytes(&u,length:MemoryLayout<PlayUniform>.stride,index:1)
      encoder.setBuffer(poseBuffer,offset:0,index:2)
      encoder.setBytes(&fit,length:MemoryLayout<QuarterFootFit>.stride,index:3)
      encoder.setBuffer(legBuffer,offset:0,index:4)
      encoder.setBytes(&joints,length:MemoryLayout<PlayerJointUniform>.stride,index:5)
      encoder.setBuffer(greeting,offset:0,index:6)
      encoder.setBuffer(skin,offset:0,index:7)
      encoder.setBuffer(output,offset:0,index:8)
      encoder.dispatchThreads(MTLSize(width:vertices.count,height:1,depth:1),
                              threadsPerThreadgroup:MTLSize(width:pipeline.threadExecutionWidth,height:1,depth:1))
      encoder.endEncoding()
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status,.completed)
      return (0..<vertices.count).map {
        let p = output.contents().bindMemory(to:SIMD4<Float>.self,capacity:vertices.count)[$0]
        return SIMD3<Float>(p.x,p.y,p.z)
      }
    }
    let actor = try place(mesh.vertices.map { QuarterVertex($0.position,$0.normal,$0.uv,[1,1,1]) },
                          skin:actorSkin,isProp:false)
    let center = PhoneProp.center
    let front = center + PhoneProp.facing*(PhoneProp.bodySize.z/2+0.0005)
    let local = [front, front+PhoneProp.across*0.01,
                 front+PhoneProp.lengthwise*0.01, front+PhoneProp.facing*0.01]
    let points = local.map { QuarterVertex($0,[0,0,1],[0,0],[1,1,1]) }
    var rigid = Data(skin[8..<56])
    for _ in points { rigid.append(contentsOf:[255,255,0]) }
    let axes = try place(points,skin:buffer(rigid),isProp:true)
    let origin = axes[0], x = simd_normalize(axes[1]-origin)
    let y = simd_normalize(axes[2]-origin), n = simd_normalize(axes[3]-origin)

    let triangles = stride(from:0,to:mesh.indices.count,by:3).map {
      (Int(mesh.indices[$0]),Int(mesh.indices[$0+1]),Int(mesh.indices[$0+2]))
    }
    let handTriangles = triangles.filter { tri in
      max(skin[56+tri.0*3+2],skin[56+tri.1*3+2],skin[56+tri.2*3+2]) >= 128
    }
    XCTAssertFalse(handTriangles.isEmpty)
    func blocked(_ start: V3, _ end: V3, _ a: V3, _ b: V3, _ c: V3) -> Bool {
      let dir = end-start, e1 = b-a, e2 = c-a, h = simd_cross(dir,e2)
      let determinant = simd_dot(e1,h)
      guard abs(determinant) > 0.0000001 else { return false }
      let f: Float = 1/determinant
      let offset = start-a, u = f*simd_dot(offset,h)
      guard u >= 0 && u <= 1 else { return false }
      let q = simd_cross(offset,e1), v = f*simd_dot(dir,q)
      guard v >= 0 && u+v <= 1 else { return false }
      let t = f*simd_dot(e2,q)
      return t > 0.001 && t < 0.999
    }
    // View from the wearer's eyes and measure unobstructed screen samples.
    let eye = V3(0,1.59,0.14)
    XCTAssertGreaterThan(simd_dot(n,eye-origin),0.05,"The screen should face Kavya's eyes")
    var clear = 0, total = 0
    for ix in 1...9 { for iy in 1...17 {
      let px = (Float(ix)/10-0.5)*PhoneProp.screenSize.x
      let py = (Float(iy)/18-0.5)*PhoneProp.screenSize.y
      let point = origin+x*px+y*py+n*0.0001
      let hidden = handTriangles.contains { triangle in
        blocked(point,eye,actor[triangle.0],actor[triangle.1],actor[triangle.2])
      }
      total += 1
      if !hidden { clear += 1 }
    }}
    var inside = 0, handSamples = 0
    var nearestHand = Float.infinity
    var nearContact = [SIMD3<Float>]()
    var backGapByBand = [Float](repeating:.infinity,count:3)
    for (a,b,c) in handTriangles {
      for i in 0...4 { for j in 0...(4-i) {
        let point = (actor[a]*Float(i)+actor[b]*Float(j)+actor[c]*Float(4-i-j))/4-origin
        let dx = simd_dot(point,x), dy = simd_dot(point,y), dz = simd_dot(point,n)
        handSamples += 1
        let awayX = max(0,abs(dx)-PhoneProp.bodySize.x/2)
        let awayY = max(0,abs(dy)-PhoneProp.bodySize.y/2)
        let awayZ = max(0,dz+0.0005,-PhoneProp.bodySize.z-0.0005-dz)
        let separation = simd_length(SIMD3<Float>(awayX,awayY,awayZ))
        nearestHand = min(nearestHand,separation)
        if separation < 0.008 { nearContact.append([dx,dy,dz]) }
        // Back contacts use three distinct lengthwise zones of the phone.
        // A single point beside the edge cannot satisfy more than one zone.
        let back = -PhoneProp.bodySize.z-0.0005
        if abs(dx) <= PhoneProp.bodySize.x/2-0.001,
           abs(dy) <= PhoneProp.bodySize.y/2-0.001, dz <= back {
          let band = min(2,max(0,Int((dy/PhoneProp.bodySize.y+0.5)*3)))
          backGapByBand[band] = min(backGapByBand[band],back-dz)
        }
        if abs(dx) < PhoneProp.bodySize.x/2-0.001 && abs(dy) < PhoneProp.bodySize.y/2-0.001
            && dz < -0.001 && dz > -PhoneProp.bodySize.z+0.001 { inside += 1 }
      }}
    }
    print("Phone grip GPU screen clear: \(clear)/\(total), hand surface samples inside handset: \(inside)/\(handSamples), nearest hand \(nearestHand) m")
    XCTAssertGreaterThanOrEqual(Float(clear)/Float(total),0.75)
    print("Phone near-contact samples \(nearContact.count), x \(nearContact.map(\.x).min() ?? 0)...\(nearContact.map(\.x).max() ?? 0), y \(nearContact.map(\.y).min() ?? 0)...\(nearContact.map(\.y).max() ?? 0), z \(nearContact.map(\.z).min() ?? 0)...\(nearContact.map(\.z).max() ?? 0)")
    print("Phone back separation by lower/middle/upper zones, metres: \(backGapByBand)")
    XCTAssertLessThanOrEqual(inside,2)
    XCTAssertLessThan(nearestHand,0.006,"The phone should remain in the hand")
    XCTAssertGreaterThanOrEqual(backGapByBand.filter { $0 < 0.006 }.count,2,
                                "The handset needs separate supports within 6 mm of its back")

    // The object is visible throughout raise/stow, so a clear held pose alone
    // cannot hide clipping while the wrist rotates.
    let actorVertices = mesh.vertices.map { QuarterVertex($0.position,$0.normal,$0.uv,[1,1,1]) }
    let rigidBuffer = try buffer(rigid)
    for weight: Float in [0.2,0.4,0.6,0.8] {
      u.phonePose.x = weight
      let posed = try place(actorVertices,skin:actorSkin,isProp:false)
      let frame = try place(points,skin:rigidBuffer,isProp:true)
      let origin = frame[0]
      let x = simd_normalize(frame[1]-origin), y = simd_normalize(frame[2]-origin)
      let n = simd_normalize(frame[3]-origin)
      var intersections = 0
      for (a,b,c) in handTriangles {
        for i in 0...4 { for j in 0...(4-i) {
          let point = (posed[a]*Float(i)+posed[b]*Float(j)+posed[c]*Float(4-i-j))/4-origin
          let dx = simd_dot(point,x), dy = simd_dot(point,y), dz = simd_dot(point,n)
          if abs(dx) < PhoneProp.bodySize.x/2-0.001 && abs(dy) < PhoneProp.bodySize.y/2-0.001
              && dz < -0.001 && dz > -PhoneProp.bodySize.z+0.001 { intersections += 1 }
        }}
      }
      print("Phone intermediate blend \(weight): \(intersections) sampled hand intersections")
      XCTAssertLessThanOrEqual(intersections,2,"The hand crossed the phone during the transition at \(weight)")
    }
  }
}
