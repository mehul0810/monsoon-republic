import AegisCore
import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class QuarterGaitSamplingTests: XCTestCase {
  func testRegionalRunSprintBlendPreservesNeighborAndPhotoCastSpeedChannels() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let probe = """
    kernel void probeRegionalRunSprint(constant Uniforms &uniforms [[buffer(0)]],
                                       device float2 *output [[buffer(1)]]) {
        output[0] = regionalRunSprintBlend(uniforms);
    }
    """
    let library = try QuarterShader.makeLibrary(device, extra: probe)
    let pipeline = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "probeRegionalRunSprint")))
    let queue = try XCTUnwrap(device.makeCommandQueue())

    func sample(_ uniforms: PlayUniform) throws -> SIMD2<Float> {
      var uniforms = uniforms
      let output = try XCTUnwrap(device.makeBuffer(length: MemoryLayout<SIMD2<Float>>.stride,
                                                    options: .storageModeShared))
      let command = try XCTUnwrap(queue.makeCommandBuffer())
      let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
      encoder.setComputePipelineState(pipeline)
      encoder.setBytes(&uniforms, length: MemoryLayout<PlayUniform>.stride, index: 0)
      encoder.setBuffer(output, offset: 0, index: 1)
      encoder.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1),
                              threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
      encoder.endEncoding()
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed, "\(String(describing: command.error))")
      return output.contents().assumingMemoryBound(to: SIMD2<Float>.self).pointee
    }

    var neighbor = PlayUniform()
    neighbor.interaction.w = 2
    neighbor.neighborPosture = [1, 3, 1, 1]
    let neighborBlend = try sample(neighbor)
    XCTAssertEqual(neighborBlend.x, 1, accuracy: 0.0001)
    XCTAssertEqual(neighborBlend.y, 0.352, accuracy: 0.001)

    var photoCast = PlayUniform()
    photoCast.interaction.w = 2
    photoCast.neighborPosture = [1, 0, 1, 1]
    photoCast.photoCastPosture = PhotoCastPosture(turn: 0, speed: 3, greeting: 0).uniform
    XCTAssertEqual(try sample(photoCast), neighborBlend)

    neighbor.interaction.w = 1
    XCTAssertEqual(try sample(neighbor), .zero)
  }

  func testLookMovesTheFaceInFourDirectionsAroundTheAnimatedNeck() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let probe = """
    kernel void probeBody(constant float4 *params [[buffer(0)]], device float4 *output [[buffer(1)]],
                          uint i [[thread_position_in_grid]]) {
        float3 p=params[7+i].xyz, n=float3(0.,0.,1.);
        float3 expected=p, expectedNormal=n;
        rotateJoint(expected,expectedNormal,params[3].xyz,params[4].xyz);
        rotateJoint(expected,expectedNormal,params[2].xyz,float3(.55*params[0].z,.45*params[0].w,params[4].w));
        output[3+i]=float4(distance(expected,params[6].xyz+rotateSkull(params[5],p-params[3].xyz)),
                           distance(expectedNormal,rotateSkull(params[5],n)),0.,0.);
        upperBody(p,n,float2(0.,params[7+i].w),params[0],params[1],params[2].xyz,params[3].xyz,params[4],params[5],params[6].xyz);
        output[i]=float4(p,1.);
        if(i==0) {
            float3 shoulder=float3(params[1].x+.19,params[2].y,params[1].z);
            float3 normal=float3(0.,0.,1.);
            upperBody(shoulder,normal,float2(0.),params[0],params[1],params[2].xyz,params[3].xyz,params[4],params[5],params[6].xyz);
            output[6]=float4(shoulder,1.);
        }
    }
    """
    let library = try QuarterShader.makeLibrary(device, extra: probe)
    let pipeline = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "probeBody")))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let layout = try DistrictLayout.loadRegion()
    let look = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "look"))
    let rig = try XCTUnwrap(QuarterLookRig(data: look))
    XCTAssertNil(QuarterLookRig(data: look.dropLast()))
    var malformed = look
    malformed[8] = 2
    XCTAssertNil(QuarterLookRig(data: malformed))
    var coincident = look
    coincident.replaceSubrange(22..<28, with: look[16..<22])
    XCTAssertNil(QuarterLookRig(data: coincident))
    let head = V4(0, 1.54, 0.05, 1), boot = V4(0.12, 0.03, 0.1, 0)
    // A low braid point and a facial landmark both have full skull influence.
    let braid = V4(0.005, 1.403, -0.204, 1)
    var s = QuarterSession(layout)
    let rest = rig.pivots(s)
    for (dx, dy) in [(450, 0), (-450, 0), (0, 360), (0, -360), (450, 360)] {
      s = QuarterSession(layout)
      s.look(dx: Float(dx), dy: Float(dy))
      s.advance(StreetSimulation.fixedStep)
      let first = simd_length(s.upperBody.angles)
      for _ in 0..<60 { s.advance(StreetSimulation.fixedStep) }
      XCTAssertLessThan(first, 0.13 * simd_length(s.upperBody.angles))
      let pivots = rig.pivots(s)
      let gaze = V4(s.upperBody.headAngles + pivots.counterTilt, s.upperBody.neckRoll)
      let skull = QuarterSkullTransform(angles: s.upperBody.angles, headAngles: gaze, neck: pivots.neck, head: pivots.head)
      // On a reversing glance the chest can still be turning the other way.
      let ribYaw = dx != 0 && dy != 0 ? -s.upperBody.ribYaw : s.upperBody.ribYaw
      let params = [s.upperBody.angles, V4(pivots.waist, ribYaw), V4(pivots.neck, 1), V4(pivots.head, 1),
                    gaze, skull.rotation, V4(skull.origin, 1), head, boot, braid]
      let output = try XCTUnwrap(device.makeBuffer(length: 7 * MemoryLayout<V4>.stride, options: .storageModeShared))
      let command = try XCTUnwrap(queue.makeCommandBuffer())
      let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
      encoder.setComputePipelineState(pipeline)
      params.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 0) }
      encoder.setBuffer(output, offset: 0, index: 1)
      encoder.dispatchThreads(MTLSize(width: 3, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 3, height: 1, depth: 1))
      encoder.endEncoding()
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed)
      let points = output.contents().bindMemory(to: V4.self, capacity: 7)
      for i in 3..<6 { XCTAssertLessThan(simd_length(points[i]), 0.000001) }
      if dx != 0 { XCTAssertLessThan((points[0].x - head.x) * (dx > 0 ? 1 : -1), -0.05) }
      if dy != 0 { XCTAssertLessThan((points[0].y - head.y) * (dy > 0 ? 1 : -1), -0.014) }
      XCTAssertEqual(points[1], V4(boot.x, boot.y, boot.z, 1))
      let span = pivots.neck.y - pivots.waist.y
      let leanZ = span * (s.upperBody.angles.y + 0.12 * s.upperBody.angles.w)
      XCTAssertEqual(points[6].z, pivots.waist.z - 0.19 * sin(ribYaw) + leanZ, accuracy: 0.00001)
      XCTAssertEqual(simd_distance(points[0], points[2]), simd_distance(head, braid), accuracy: 0.0002)
    }
    s.input.control = true
    for _ in 0..<60 { s.advance(StreetSimulation.fixedStep) }
    let low = rig.pivots(s)
    XCTAssertGreaterThan(rest.neck.y - low.neck.y, 0.26)
    XCTAssertGreaterThan(rest.waist.y - low.waist.y, 0.22)
    s.focusLost()
    XCTAssertEqual(s.upperBody.angles, .zero)
    XCTAssertEqual(s.upperBody.ribYaw, 0)
  }

  func testTorsoCarriesMomentumThroughBrakingAtDifferentStepSizes() {
    func sample(_ hz: Int) -> [Float] {
      var body = QuarterUpperBody()
      var values = [Float]()
      for load: Float in [12,-12,0] {
        for _ in 0..<(hz/5) {
          body.advance(1/Float(hz),acceleration:[0,-load],facing:0,turnRate:0,stride:1,
                       viewYaw:0,viewPitch:0.21,reaching:false)
          values.append(body.angles.y)
        }
      }
      return values
    }
    let coarse = sample(30), fine = sample(120)
    for i in coarse.indices {
      XCTAssertEqual(coarse[i],fine[4*i+3],accuracy:0.00001)
      XCTAssertLessThanOrEqual(abs(coarse[i]),0.09)
    }
    XCTAssertGreaterThan(coarse[5],0.06)
    XCTAssertGreaterThan(coarse[6],0)
    XCTAssertLessThan(coarse[11],-0.04)
    XCTAssertLessThan(abs(coarse[17]),0.02)
  }

  func testSkullLeadsNeckAndSettlesWithoutSnappingOnReversal() throws {
    var s = QuarterSession(try DistrictLayout.loadQuarter())
    s.look(dx: 400, dy: 100)
    for _ in 0..<5 { s.advance(StreetSimulation.fixedStep) }
    let earlyHead = s.upperBody.headAngles.x / 0.45, earlyNeck = s.upperBody.angles.z
    XCTAssertLessThan(earlyHead, 1.8 * earlyNeck)
    XCTAssertLessThan(earlyNeck, -0.02)
    let before = s.upperBody.headAngles.x
    s.look(dx: -800, dy: -200)
    s.advance(StreetSimulation.fixedStep)
    XCTAssertLessThan(abs(s.upperBody.headAngles.x - before), 0.025)
    for _ in 0..<90 { s.advance(StreetSimulation.fixedStep) }
    XCTAssertGreaterThan(s.upperBody.headAngles.x, 0.2)
    XCTAssertEqual(s.upperBody.headAngles.x / 0.45, s.upperBody.angles.z, accuracy: 0.0001)
    s.focusLost()
    XCTAssertEqual(s.upperBody.headAngles, .zero)
    XCTAssertEqual(s.upperBody.neckRoll, 0)
    XCTAssertEqual(s.upperBody.ribYaw, 0)
  }

  func testWideLookLeadsRibsAndSettlesSymmetrically() throws {
    let dt: Float = 1 / 60
    var settled: [QuarterUpperBody] = []
    for direction: Float in [-1, 1] {
      var body = QuarterUpperBody()
      func advance(_ yaw: Float) {
        body.advance(dt, acceleration: .zero, facing: 0, turnRate: 0, stride: 0,
                     viewYaw: yaw, viewPitch: 0.21, reaching: false)
      }
      var halfHead: Int?, halfNeck: Int?, halfRib: Int?
      for step in 1...180 {
        advance(direction * .pi / 2)
        if halfHead == nil && abs(body.headAngles.x) >= 0.85 * 0.45 / 2 { halfHead = step }
        if halfNeck == nil && abs(body.angles.z) >= 0.85 / 2 { halfNeck = step }
        if halfRib == nil && abs(body.ribYaw) >= 0.85 * 0.23 / 2 { halfRib = step }
      }
      let h = try XCTUnwrap(halfHead), n = try XCTUnwrap(halfNeck), r = try XCTUnwrap(halfRib)
      XCTAssertLessThan(h, n)
      XCTAssertLessThan(n, r)
      XCTAssertLessThan(r, 180)
      if direction > 0 {
        print("Wide look at 60 Hz | half-target steps head=\(h), neck=\(n), ribs=\(r) | settled yaw head=\(body.headAngles.x), neck=\(body.angles.z), ribs=\(body.ribYaw)")
      }
      XCTAssertGreaterThan(abs(body.angles.z), 0.80)
      XCTAssertEqual(body.headAngles.x, body.angles.z * 0.45, accuracy: 0.0001)
      XCTAssertEqual(body.ribYaw, body.angles.z * 0.23, accuracy: 0.0001)
      settled.append(body)

      var opposed = false
      for _ in 0..<60 {
        let before = body.ribYaw
        advance(-direction * .pi / 2)
        XCTAssertLessThan(abs(body.ribYaw - before), 0.025)
        if body.angles.z * body.ribYaw < 0 { opposed = true }
      }
      XCTAssertTrue(opposed, "rib cage should follow the reversed neck motion with a delay")
      for _ in 0..<120 { advance(-direction * .pi / 2) }
      XCTAssertEqual(body.ribYaw, body.angles.z * 0.23, accuracy: 0.0001)
    }
    XCTAssertEqual(settled[0].angles.z, -settled[1].angles.z, accuracy: 0.0001)
    XCTAssertEqual(settled[0].headAngles.x, -settled[1].headAngles.x, accuracy: 0.0001)
    XCTAssertEqual(settled[0].ribYaw, -settled[1].ribYaw, accuracy: 0.0001)
  }

  func testSideGlancesBendTheNeckWhileKeepingTheEyesCloserToLevel() {
    for direction: Float in [-1, 1] {
      var body = QuarterUpperBody()
      func step(_ cameraYaw: Float, reaching: Bool = false) {
        body.advance(1 / 60, acceleration: .zero, facing: 0, turnRate: 0, stride: 0,
                     viewYaw: cameraYaw, viewPitch: 0.21, reaching: reaching)
      }
      for _ in 0..<120 { step(-direction * 0.2) }
      XCTAssertLessThan(abs(body.neckRoll), 0.005)
      for _ in 0..<120 { step(-direction * .pi / 2) }
      XCTAssertGreaterThan(direction * body.neckRoll, 0.06)
      XCTAssertLessThan(direction * body.neckRoll, 0.11)
      let head = V3(0, 0.10, 0), right = V3(1, 0, 0)
      func skull(_ headRoll: Float) -> QuarterSkullTransform {
        let angles = V4(body.headAngles.x, body.headAngles.y, headRoll, body.neckRoll)
        return QuarterSkullTransform(angles: body.angles, headAngles: angles, neck: .zero, head: head)
      }
      let balanced = skull(body.headAngles.z), unbalanced = skull(0)
      XCTAssertGreaterThan(direction * balanced.origin.x, 0.005)
      let eyeSlope = abs(simd_quatf(vector: balanced.rotation).act(right).y)
      let uncompensatedSlope = abs(simd_quatf(vector: unbalanced.rotation).act(right).y)
      XCTAssertGreaterThan(eyeSlope, 0.005)
      XCTAssertLessThan(eyeSlope, 0.85 * uncompensatedSlope)
      for _ in 0..<120 {
        let previous = body.neckRoll
        step(direction * .pi / 2)
        XCTAssertLessThan(abs(body.neckRoll - previous), 0.01)
      }
      XCTAssertLessThan(direction * body.neckRoll, -0.06)
      for _ in 0..<120 { step(direction * .pi / 2, reaching: true) }
      XCTAssertLessThan(abs(body.neckRoll) + abs(body.headAngles.z), 0.0001)
    }
  }

  func testLookingAcrossBehindSeamKeepsResponsesNearNeutral() {
    var left = QuarterUpperBody(), right = QuarterUpperBody()
    for _ in 0..<120 {
      left.advance(1 / 60, acceleration: .zero, facing: 0, turnRate: 0, stride: 0,
                   viewYaw: .pi - 0.0001, viewPitch: 0.21, reaching: false)
      right.advance(1 / 60, acceleration: .zero, facing: 0, turnRate: 0, stride: 0,
                    viewYaw: -.pi + 0.0001, viewPitch: 0.21, reaching: false)
    }
    XCTAssertLessThan(abs(left.angles.z - right.angles.z), 0.001)
    XCTAssertLessThan(abs(left.headAngles.x - right.headAngles.x), 0.001)
    XCTAssertLessThan(abs(left.ribYaw - right.ribYaw), 0.001)
  }

  func testStraightGaitsPartiallySteadyTheHeadAroundTheirAuthoredPosture() throws {
    let rig = try XCTUnwrap(QuarterLookRig(data: Data(contentsOf:
      DistrictDecoration.quarterResource("kavya", extension: "look"))))
    let layout = try DistrictLayout.loadQuarter()
    for pace in 0..<4 {
      var s = QuarterSession(layout)
      s.scene.player.position = [-1, 34]
      s.yaw = .pi
      s.facing = s.yaw
      s.input.option = pace == 1
      s.input.shift = pace == 2
      s.input.key(13, pressed: true)
      if pace == 3 { s.input.key(8, pressed: true) }
      for _ in 0..<50 { s.advance(StreetSimulation.fixedStep) }
      var baked: [SIMD2<Float>] = [], corrected: [SIMD2<Float>] = []
      for _ in 0..<60 {
        s.advance(StreetSimulation.fixedStep)
        let p = rig.pivots(s), axis = p.head - p.neck
        let tilt = SIMD2(atan2(axis.z, axis.y), atan2(axis.x, axis.y))
        let upper = s.upperBody.headAngles + p.counterTilt
        baked.append(tilt)
        corrected.append(tilt + SIMD2(upper.y, upper.z))
      }
      for component in 0..<2 {
        func span(_ values: [SIMD2<Float>]) -> Float {
          let samples = values.map { $0[component] }
          return samples.max()! - samples.min()!
        }
        XCTAssertGreaterThan(span(baked), 0.01, "pace \(pace)")
        XCTAssertGreaterThan(span(corrected), 0.22 * span(baked), "pace \(pace)")
        XCTAssertLessThan(span(corrected), 0.72 * span(baked), "pace \(pace)")
      }
    }
  }

  func testMetalGaitArcsAgreeWithCPUAndEaseThroughKeyPoses() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Requires a Metal GPU") }
    let probe = """
    kernel void probeGait(device const PackedPose *poses [[buffer(0)]],
                          device const uint4 *queries [[buffer(1)]],
                          device float4 *result [[buffer(2)]], uint i [[thread_position_in_grid]]) {
        uint4 q = queries[i];
        float3x2 v = poseSample(poses, q.y, int(q.x), int(q.z), as_type<float>(q.w), true);
        result[i] = float4(v[0].x, v[1].x, v[2].x, 1.);
    }
    """
    let library = try QuarterShader.makeLibrary(device, extra: probe)
    let pipeline = try device.makeComputePipelineState(function: XCTUnwrap(library.makeFunction(name: "probeGait")))
    let mesh = try DistrictDecoration.authoredMesh("kavya")
    let count = mesh.vertices.count
    let data = try Data(contentsOf: DistrictDecoration.quarterResource("kavya", extension: "poses"))
    guard data.count == 16 + 12 * 12 * count * 12 else { return XCTFail("Unexpected pose stream length") }
    // Sample the original mesh near a hand, a knee and a shoe at every gait key,
    // including the wrap from the last key into the next stride.
    let targets: [SIMD3<Float>] = [[0.31, 0.81, 0], [0.13, 0.48, 0], [-0.14, 0.03, 0.08]]
    let vertices = try targets.map { target in
      try XCTUnwrap(mesh.vertices.indices.min {
        simd_distance_squared(mesh.vertices[$0].position, target) < simd_distance_squared(mesh.vertices[$1].position, target)
      })
    }
    var queries: [SIMD4<UInt32>] = []
    var expected: [SIMD3<Float>] = []
    var linearJump: Float = 0
    let epsilon: Float = 1 / 128
    for clip in [1, 10, 2, 4] {
      for vertex in vertices {
        func key(_ frame: Int) -> SIMD3<Float> {
          let pos = 16 + ((clip * 12 + (frame + 12) % 12) * count + vertex) * 12
          return data.withUnsafeBytes { bytes in
            func axis(_ lane: Int) -> Float {
              Float(bytes.loadUnaligned(fromByteOffset: pos + lane * 2, as: Int16.self)) * 0.001
            }
            return [axis(0), axis(1), axis(2)]
          }
        }
        for frame in 0..<12 {
          linearJump += simd_length(key(frame + 1) - 2 * key(frame) + key(frame - 1))
          for offset in [-epsilon, 0, epsilon, 0.5] {
            let cycle = (Float(frame) + offset) / 12
            let phase = (cycle - floor(cycle)) * 12
            let k = Int(phase)
            expected.append(try XCTUnwrap(MonotoneCubic.sample(previous: key(k - 1), start: key(k),
              end: key(k + 1), next: key(k + 2), progress: phase - Float(k))))
            queries.append([UInt32(count), UInt32(vertex), UInt32(clip), cycle.bitPattern])
          }
        }
      }
    }
    let poses = try data.withUnsafeBytes { bytes in
      try XCTUnwrap(device.makeBuffer(bytes: bytes.baseAddress! + 16, length: data.count - 16))
    }
    let input = try queries.withUnsafeBytes { bytes in
      try XCTUnwrap(device.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count))
    }
    let output = try XCTUnwrap(device.makeBuffer(length: queries.count * MemoryLayout<SIMD4<Float>>.stride,
                                                  options: .storageModeShared))
    let queue = try XCTUnwrap(device.makeCommandQueue())
    let command = try XCTUnwrap(queue.makeCommandBuffer())
    let encoder = try XCTUnwrap(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    for (i, buffer) in [poses, input, output].enumerated() { encoder.setBuffer(buffer, offset: 0, index: i) }
    encoder.dispatchThreads(MTLSize(width: queries.count, height: 1, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    XCTAssertEqual(command.status, .completed)
    let results = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: queries.count)
    func position(_ i: Int) -> SIMD3<Float> {
      let p = results[i]
      return [p.x, p.y, p.z]
    }
    for i in expected.indices { XCTAssertLessThan(simd_distance(position(i), expected[i]), 0.00001) }
    var curvedJump: Float = 0
    for i in stride(from: 0, to: queries.count, by: 4) {
      curvedJump += simd_length(position(i + 2) - 2 * position(i + 1) + position(i)) / epsilon
    }
    XCTAssertGreaterThan(linearJump, 0.1)
    XCTAssertLessThan(curvedJump, linearJump * 0.10)
  }
}
