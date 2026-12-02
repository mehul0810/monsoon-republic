import AegisCore
import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class SeatedLookRenderingTests: XCTestCase {
  func testPackagedDriverGlanceAndSteeringKeepHandsOnRim() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let shader = try String(contentsOf: DistrictDecoration.quarterResource("Quarter", extension: "metal"), encoding: .utf8)
    // Exercise the actual player vertex placement path, including clip 5, joint
    // weights, model transform and the same joint uniforms as the renderer.
    let probe = """
    kernel void seatedProbe(device const Vtx *vertices [[buffer(0)]], constant Uniforms &u [[buffer(1)]],
                            device const PackedPose *poses [[buffer(2)]], constant FootFit &fit [[buffer(3)]],
                            device const uchar *weights [[buffer(4)]], constant PlayerJointUniform &joints [[buffer(5)]],
                            device const float4 *greeting [[buffer(6)]], device const float4 *phone [[buffer(7)]],
                            device float4 *out [[buffer(8)]],
                            uint i [[thread_position_in_grid]]) {
        out[i] = float4(placed(i,vertices,u,poses,fit,weights,joints,greeting,phone,(device const SkeletalInfluence *)weights,fit.joints,poses,poses,poses,poses,poses).world, 1.);
    }
    """
    let library = try device.makeLibrary(source: shader + "\n" + probe, options: nil)
    let pipeline = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "seatedProbe")))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let look = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "look"))
    let rig = try XCTUnwrap(QuarterLookRig(data: look))
    var session = QuarterSession(try DistrictLayout.loadQuarter())
    session.scene.driving = true
    session.yaw = session.scene.car.heading
    let seatPivots = rig.pivots(session, seatedBlend: 1)
    XCTAssertEqual(seatPivots.neck.y, 0.493, accuracy: 0.001)
    XCTAssertEqual(seatPivots.head.y, 0.587, accuracy: 0.001)
    let straight = DriverSteeringPose(frontWheelAngle: 0)
    let neutral = PlayerJointUniform(session: session, lookRig: rig, seatedBlend: 1, steering: straight)
    let parked = session
    session.look(dx: 450, dy: 180)
    for _ in 0..<90 { session.advance(StreetSimulation.fixedStep) }
    let looking = PlayerJointUniform(session: session, lookRig: rig, seatedBlend: 1, steering: straight)
    XCTAssertGreaterThan(simd_length(session.upperBody.angles) + simd_length(session.upperBody.headAngles), 0.1)

    func sample(_ name: String, hasSamples: Bool) throws -> (base: [SIMD3<Float>], turned: [SIMD3<Float>]) {
      let mesh = try DistrictDecoration.authoredMesh(name)
      let count = mesh.vertices.count
      let pose = try Data(contentsOf: DistrictDecoration.quarterResource(name, extension: "poses"))
      XCTAssertEqual(pose.count, 16 + 144 * count * 12)
      let contactURL = try DistrictDecoration.quarterResource(name, extension: "feet")
      let contact = try XCTUnwrap(QuarterFootContact.read(from: contactURL, vertices: count, hasSamples: hasSamples))
      let vertices = mesh.vertices.map { QuarterVertex($0.position, $0.normal, $0.uv, [1, 1, 1]) }
      let vb = try vertices.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)) }
      let pb = try pose.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes: $0.baseAddress! + 16, length: pose.count - 16)) }
      let wb = try contact.weights.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)) }
      // Nonzero arm weights make any seated gesture leakage observable.
      let greeting = Data(repeating: 0, count: 32) + Data(repeating: 255, count: count * 2)
      let gb = try greeting.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)) }
      let phone = Data(repeating: 0, count: 48) + Data(repeating: 255, count: count * 3)
      let phoneBuffer = try phone.withUnsafeBytes { try XCTUnwrap(device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)) }
      var u = PlayUniform()
      // Driver model includes a 180-degree model-space turn; set car heading to zero.
      u.model = simd_float4x4(diagonal: [-1, 1, -1, 1])
      u.motion.w = 1
      u.phase.z = Float(count)
      var fit = QuarterFootFit()
      func placed(_ joints: PlayerJointUniform) throws -> [SIMD3<Float>] {
        var jointBytes = joints
        let output = try XCTUnwrap(device.makeBuffer(length: count * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared))
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(vb, offset: 0, index: 0)
        encoder.setBytes(&u, length: MemoryLayout<PlayUniform>.stride, index: 1)
        encoder.setBuffer(pb, offset: 0, index: 2)
        encoder.setBytes(&fit, length: MemoryLayout<QuarterFootFit>.stride, index: 3)
        encoder.setBuffer(wb, offset: 0, index: 4)
        encoder.setBytes(&jointBytes, length: MemoryLayout<PlayerJointUniform>.stride, index: 5)
        encoder.setBuffer(gb, offset: 0, index: 6)
        encoder.setBuffer(phoneBuffer, offset: 0, index: 7)
        encoder.setBuffer(output, offset: 0, index: 8)
        encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: min(count, pipeline.threadExecutionWidth), height: 1, depth: 1))
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed, "\(String(describing: command.error))")
        let p = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
        return (0..<count).map { [p[$0].x, p[$0].y, p[$0].z] }
      }
      let base = try placed(neutral), turned = try placed(looking)
      u.castClimate.w = 1
      let seatedGreeting = try placed(neutral)
      XCTAssertEqual(base, seatedGreeting, "Greeting moved a seated driver")
      u.castClimate.w = 0
      u.phonePose.x = 1
      let seatedPhone = try placed(neutral)
      XCTAssertEqual(base, seatedPhone, "Phone pose moved a seated driver")
      u.phonePose.x = 0
      let weights = [UInt8](contact.weights)
      let cervical = (0..<count).filter { Int(weights[$0 * 8 + 6]) + Int(weights[$0 * 8 + 7]) >= 128 }
      XCTAssertFalse(cervical.isEmpty)
      var maximumNeckTravel: Float = 0
      // Sample the actual seated shader at both locks, at every authored key
      // and between keys. Moving the camera and turning the wheel are independent.
      let pads = [1171, 1164, 1138, 1119, 1116, 1208, 317, 302, 284, 263, 351, 359]
      let center = V3(0.365, 0.87, -0.165)
      let axle = simd_normalize(V3(0, 0.055, 0.1735))
      var maximumGripError: Float = 0
      var worstPad = 0, worstStep = 0
      for step in -10...10 where step != 0 {
        var driver = parked
        let amount = Float(step) / 10
        driver.steerAngle = amount * QuarterSession.lowSpeedSteeringLock
        let steering = DriverSteeringPose(frontWheelAngle: driver.steerAngle)
        let joints = PlayerJointUniform(session: driver, lookRig: rig, seatedBlend: 1, steering: steering)
        let steered = try placed(joints)
        for i in cervical {
          maximumNeckTravel = max(maximumNeckTravel, simd_distance(steered[i], base[i]))
        }
        if hasSamples {
          XCTAssertLessThan(simd_distance(base[0], steered[0]), 0.001, "Parked steering moved the face")
          if abs(step) == 10 {
            let glancing = PlayerJointUniform(session: session, lookRig: rig, seatedBlend: 1, steering: steering)
            let glance = try placed(glancing)
            XCTAssertGreaterThan(simd_distance(glance[0], steered[0]), 0.025)
            for i in pads { XCTAssertLessThan(simd_distance(glance[i], steered[i]), 0.00001) }
          }
          let rotation = simd_quatf(angle: -amount * .pi / 4, axis: axle)
          for i in pads {
            let rest = base[i] + DriverEntry.seat
            let expected = center + rotation.act(rest - center)
            let onWheel = steering.transform * SIMD4<Float>(rest, 1)
            XCTAssertLessThan(simd_distance(expected, V3(onWheel.x, onWheel.y, onWheel.z)), 0.00001)
            let error = simd_distance(expected, steered[i] + DriverEntry.seat)
            if error > maximumGripError {
              maximumGripError = error
              worstPad = i
              worstStep = step
            }
          }
        } else if abs(step) == 10 {
          let travel = zip(base, steered).map { simd_distance($0.0, $0.1) }
          XCTAssertGreaterThan(try XCTUnwrap(travel.max()), 0.06, "Sleeves must follow the arms")
          for i in mesh.vertices.indices where mesh.vertices[i].position.y < 0.15 {
            XCTAssertLessThan(travel[i], 0.001, "Seated steering moved a shoe")
          }
        }
      }
      if hasSamples {
        XCTAssertLessThan(maximumGripError, 0.003, "Hand pad \(worstPad) slipped on steering step \(worstStep)")
        print("Seated steering maximum sampled grip error: \(maximumGripError) m")
      }
      XCTAssertLessThan(maximumNeckTravel, 0.002, "Steering displaced neck or collar skin in \(name)")
      print("Steering \(name): \(cervical.count) neck and skull vertices, max travel \(maximumNeckTravel) m")
      var unchanged = 0
      var maximum: Float = 0
      for i in 0..<count where weights[i * 8 + 6] == 0 && weights[i * 8 + 7] == 0 {
        unchanged += 1
        maximum = max(maximum, simd_distance(base[i], turned[i]))
      }
      XCTAssertGreaterThan(unchanged, 0, "Expected unweighted vertices in \(name)")
      XCTAssertLessThan(maximum, 0.00001, "Unweighted vertices moved in \(name)")
      print("Seated look \(name): \(unchanged)/\(count) unweighted vertices, max displacement \(maximum) m")
      return (base, turned)
    }
    let body = try sample("kavya", hasSamples: true)
    let outfit = try sample("kavya-outfit", hasSamples: false)
    func displacement(_ pair: (base: [SIMD3<Float>], turned: [SIMD3<Float>]), _ i: Int) -> Float {
      simd_distance(pair.base[i], pair.turned[i])
    }
    try checkSeatedGrip(body.base)
    XCTAssertGreaterThan(displacement(body, 0), 0.025)
    // Positive camera yaw turns the face toward +X after the driver's π turn.
    XCTAssertGreaterThan(body.turned[0].x - body.base[0].x, 0.015)
    XCTAssertGreaterThan(displacement(body, 140), 0.003)
    XCTAssertLessThan(displacement(body, 1277), 0.00001)
    XCTAssertLessThan(displacement(body, 440), 0.00001)
    XCTAssertGreaterThan(displacement(outfit, 761), 0.003)
    print("Seated look displacement metres: face \(displacement(body, 0)), neck \(displacement(body, 140)), collar \(displacement(outfit, 761)), palms \(displacement(body, 1277)), \(displacement(body, 440))")
  }

  private func checkSeatedGrip(_ pose: [V3]) throws {
    let wheel = try DistrictDecoration.authoredMesh("quarter-steering")
    let trim = try XCTUnwrap(wheel.submeshes.first { $0.material.rawValue == 1 })
    let center = V3(0.365, 0.87, -0.165)
    let axial = simd_normalize(V3(0, 0.055, 0.1735))
    let indices = Array(wheel.indices[trim.indexRange])
    var rim: [(V3, V3, V3)] = []
    for i in stride(from: 0, to: indices.count, by: 3) {
      let p = indices[i..<(i + 3)].map { wheel.vertices[Int($0)].position }
      // Exclude the hub, which uses the same trim material.
      if p.allSatisfy({ hypot($0.x - center.x, $0.y - center.y) > 0.15 }) {
        rim.append((p[0], p[1], p[2]))
      }
    }
    XCTAssertFalse(rim.isEmpty)
    func edgeDistance(_ p: V3, _ a: V3, _ b: V3) -> Float {
      let d = b - a
      let u = min(1, max(0, simd_dot(p - a, d) / simd_length_squared(d)))
      return simd_distance(p, a + u * d)
    }
    func distance(_ p: V3, _ face: (V3, V3, V3)) -> Float {
      let (a, b, c) = face
      let n = simd_normalize(simd_cross(b - a, c - a))
      if simd_dot(simd_cross(b - a, p - a), n) >= 0,
         simd_dot(simd_cross(c - b, p - b), n) >= 0,
         simd_dot(simd_cross(a - c, p - c), n) >= 0 {
        return abs(simd_dot(p - a, n))
      }
      return min(edgeDistance(p, a, b), edgeDistance(p, b, c), edgeDistance(p, c, a))
    }
    // Each palm patch spans one original mesh edge. Both endpoints stay near
    // the rim as the curl brings the proximal endpoint onto the opposing side.
    let fingers = [[1171, 1164, 1138, 1119], [317, 302, 284, 263]]
    let palms = [(1116, 1208), (351, 359)]
    for (digits, palm) in zip(fingers, palms) {
      for vertex in digits + [palm.0, palm.1] {
        let p = DriverEntry.seat + pose[vertex]
        let separation = try XCTUnwrap(rim.lazy.map { distance(p, $0) }.min())
        XCTAssertLessThan(separation, 0.006, "Steering pad \(vertex) lost the grip")
        let side = simd_dot(p - center, axial)
        if vertex == palm.1 { XCTAssertGreaterThan(side, 0) }
        if digits.contains(vertex) { XCTAssertLessThan(side, 0) }
      }
    }
    let skin = try DistrictDecoration.authoredMesh("kavya")
    struct Seam: Hashable {
      let position: V3
      let normal: V3
    }
    var first: [Seam: Int] = [:]
    for (i, v) in skin.vertices.enumerated() {
      let seam = Seam(position: v.position, normal: v.normal)
      if let j = first[seam] {
        XCTAssertEqual(pose[i], pose[j], "The seated pose split a UV seam at \(i)")
      } else { first[seam] = i }
    }
  }
}
