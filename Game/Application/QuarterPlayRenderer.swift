import AegisCore
import AegisAssets
import AegisMetal
import Foundation
import Metal
import MonsoonAssets
import MonsoonMissions
import MonsoonWorld
import simd

/// Both the renderer and GPU probes compile the shipped material source with AEGIS.
enum QuarterShader {
  static func makeLibrary(_ device: any MTLDevice, extra: String = "") throws -> any MTLLibrary {
    let shader = try DistrictDecoration.quarterResource("Quarter", extension: "metal")
    let lamps = QuarterStreetscape.lampStations.map { String($0) }.joined(separator:",")
    let columns = CityPlan.ringRoads.map { String($0) }.joined(separator:",")
    let rows = CityPlan.avenueCrossings.map { String($0) }.joined(separator:",")
    let streets = "#define MR_RING_ROADS \(columns)\n#define MR_CROSS_ROADS \(rows)\n"
    var source = streets + "#define MR_AVENUE_LAMPS \(lamps)\n" + (try String(contentsOf: shader, encoding: .utf8))
    // Compact trusted bundled Metal only. Keep line numbers, preprocessor
    // lines and caller-supplied probes intact under the 256 KiB limit.
    func compact(_ text: String) -> String {
      text.split(separator:"\n",omittingEmptySubsequences:false).map { line in
        let body = line.drop(while: { $0 == " " || $0 == "\t" })
        return body.hasPrefix("//") ? body.prefix(0) : body
      }.joined(separator:"\n")
    }
    source = compact(source)
    if RegionalAtlas.landscape {
      let prefix = try DistrictDecoration.quarterResource("Landscape", extension: "metal")
      // This study changes shader cost. Leave frame scheduling and
      // texture budgets independent, including on the ordinary path.
      let detail = DenseCoast.enabled || ProcessInfo.processInfo.environment["MR_DISTRICT_DETAIL"] == "1"
      let options = "#define MR_DENSE_COAST \(DenseCoast.enabled ? 1 : 0)\n#define MR_LANDSCAPE 1\n#define MR_DISTRICT_DETAIL \(detail ? 1 : 0)\n"
      source = options + compact(try String(contentsOf: prefix, encoding: .utf8)) + "\n" + source
    }
    return try SurfaceShaderLibrary.makeLibrary(device: device, source: source + "\n" + extra)
  }
}

private let identity = matrix_identity_float4x4
private func translate(_ p: V3) -> simd_float4x4 {
  var m = identity
  m.columns.3 = V4(p, 1)
  return m
}
private func rotate(_ angle: Float, _ axis: V3) -> simd_float4x4 {
  simd_float4x4(simd_quatf(angle: angle, axis: axis))
}
private func look(_ eye: V3, _ target: V3) -> simd_float4x4 {
  let z = simd_normalize(eye - target)
  let x = simd_normalize(simd_cross([0, 1, 0], z))
  let y = simd_cross(z, x)
  return simd_float4x4(rows: [
    V4(x, -simd_dot(x, eye)), V4(y, -simd_dot(y, eye)), V4(z, -simd_dot(z, eye)), [0, 0, 0, 1],
  ])
}
struct PlayUniform {
  var vp = identity, light = identity, model = identity, inverseVP = identity
  var eye = V4.zero, color = V4(repeating: 1), surface = V4.zero, motion = V4.zero, phase = V4.zero,
    interaction = V4.zero, posture = V4.zero, weather = V4.zero, sunlight = V4.zero,
    carLamps = V4.zero, clipPlane = V4(0, 0, 0, 1), roadReflection = V4.zero, ambientContact = V4.zero, bedrock = V4.zero,
    teaMinimum = V4.zero, teaMaximum = V4.zero, roomLight = V4.zero, roomBounds = V4.zero, homeWindow = V4.zero, homeOpening = V4.zero, castClimate = V4.zero,
    shopBounds = V4.zero, shopDoor = V4.zero, shopCanopy = V4.zero, shopHeight = V4.zero,
    phonePose = V4.zero, skeletal = V4.zero, bungalowLighting = V4(repeating: -1), garmentDynamics = V4.zero, faceOverlay = V4.zero, garmentGrip = V4.zero, neighborMotion = V4.zero, neighborPosture = V4.zero,
    photoCastPosture = V4.zero, lowlandAir = V4.zero
  var teaStudy = V4.zero, teaPeople = V4.zero
  var teaTracksA = identity, teaTracksB = identity
  var teaTrackBounds = V4.zero
  var refinement = V4.zero
  var regionalWindow = V4.zero
  var terrainWindow = V4.zero
  var districtStudy = V4.zero
  var shopFloors = V4.zero
  var timber = V4.zero, timberLayer = V4.zero, timberDetail = V4.zero
  var stone = V4.zero, stoneLayer = V4.zero, stoneDetail = V4.zero
  var living = V4.zero, trafficA = V4.zero, trafficB = V4.zero, quality = V4.zero
  var shoes = simd_float4x4(columns: (.zero,.zero,.zero,.zero))
  var walkers = simd_float4x4(columns: (.zero,.zero,.zero,.zero))
  var marketCar = V4.zero, marketAxle = V4.zero
  var textile = V4.zero
  var playerSoles = simd_float4x4(columns: (.zero,.zero,.zero,.zero))
  var launch = V4.zero
  var wheelPlane = V4.zero
  var commuterFrames = simd_float4x4(diagonal:.zero)
  var vehicleClip = identity
  var washNear = simd_float4x4(diagonal:.zero), washFar = simd_float4x4(diagonal:.zero)

  /// Keep the plate, lamp lenses and body on one clip-space origin. At the
  /// harbour the plate clears its backing by 4 mm, less than the depth
  /// error of two independently rounded world-to-clip products. The motion
  /// pass still needs the engine's exact world-space depth computation.
  mutating func projectVehicle(matchMotion: Bool) {
    quality.z = matchMotion ? 0 : 1
    if !matchMotion { vehicleClip = vp * model }
  }
}
/// The cabin wheel and both baked arm poses share the actual front-wheel angle.
struct DriverSteeringPose {
  static let center = V3(0.365, 0.87, -0.165)
  static let axis = simd_normalize(V3(0, 0.055, 0.1735))
  private let fraction: Float

  init(frontWheelAngle: Float) {
    // Viewed from the driver's seat, a right turn rotates clockwise.
    fraction = -min(1, max(-1, frontWheelAngle / QuarterSession.lowSpeedSteeringLock))
  }

  // Seated clip 5 starts at neutral and has five 9-degree steps in each
  // direction. Negative cycles wrap through frame 11 on the way to frame 7.
  var cycle: Float { fraction * (5.0 / 12.0) }
  var transform: simd_float4x4 {
    translate(Self.center) * rotate(fraction * (.pi / 4), Self.axis) * translate(-Self.center)
  }
}

struct PlayerJointUniform {
  var bodyMotion = V4.zero, waistAndTurn = V4.zero, neckPivot = V4.zero,
    headPivot = V4.zero, headAngles = V4.zero, skullRotation = V4.zero, skullOrigin = V4.zero

  var steeringCycle: Float

  init(session s: QuarterSession, lookRig: QuarterLookRig, seatedBlend: Float,
       steering: DriverSteeringPose) {
    steeringCycle = steering.cycle
    let body = s.upperBody
    guard s.transfer?.entering != true, s.teaReach < 1,
          s.stride > 0.0001 || simd_length_squared(body.angles) > 0.000001
          || simd_length_squared(body.headAngles) > 0.000001 || abs(body.neckRoll) > 0.001
          || abs(body.ribYaw) > 0.001 else { return }
    let pivots = lookRig.pivots(s, seatedBlend: seatedBlend)
    let weight = 1 - s.teaReach
    bodyMotion = body.angles * weight
    waistAndTurn = V4(pivots.waist, body.ribYaw * weight)
    neckPivot = V4(pivots.neck, 1)
    headPivot = V4(pivots.head, 1)
    headAngles = V4(body.headAngles + pivots.counterTilt, body.neckRoll) * weight
    let skull = QuarterSkullTransform(angles: bodyMotion, headAngles: headAngles,
                                      neck: pivots.neck, head: pivots.head)
    skullRotation = skull.rotation
    skullOrigin = V4(skull.origin, 1)
  }
}
private struct PlayDraw {
  var cityPlan: CityDrawPlan?
  var clipBounds: StaticClipBounds?
  var indirectIndex: Int?
  var coarseCount: Int?
  var refinement = V4.zero
  var textile = V4.zero
  let vertices: any MTLBuffer
  var indices: (any MTLBuffer)?
  var offset = 0
  var count: Int
  let color: V3
  let surface: V4
  var texture: (any MTLTexture)?
  var detailNormal: (any MTLTexture)?
  var detailRoughness: (any MTLTexture)?
}

struct QuarterViewpoint {
  let eye: V3, target: V3
  var playerFacing: Float? = nil
  static func follow(_ s: QuarterSession, occluders: CameraOccluders) -> Self {
    let layout = s.layout
    let blockers = layout.pedestrianObstacles + (KavyaBungalow.isLayout(layout) ? s.bungalowDoors.blockers : [])
    if s.observingTea {
      let p = s.scene.player.position
      let target = V3((p.x + QuarterSession.tap.x) / 2, 1.16, (p.y + QuarterSession.tap.y) / 2)
      let intended = V3(p.x - 0.56, 1.42, p.y + 1.34)
      let eye = FollowCamera.clearEye(
        anchor: p, target: target, eye: intended,
        blockers: blockers, occluders: occluders)
      return Self(eye: eye, target: target)
    }
    let car = s.scene.car.position
    var drive: Float = s.scene.driving ? 1 : 0
    var anchor = s.scene.controlledPose.position
    if let transfer = s.transfer {
      if let entry = transfer.entry {
        let pose = entry.frame(transfer.progress)
        drive = pose.chase
        let f = s.scene.car.forward
        let pos = car + SIMD2(-f.y, f.x) * pose.root.x - f * pose.root.z
        anchor = pos + (car - pos) * drive
      } else {
        let t = 1 - transfer.progress
        drive = t * t * (3 - 2 * t)
        anchor = transfer.outside + (car - transfer.outside) * drive
      }
    }
    let near: Float = s.shoulderView ? 1 - drive : 0
    // The shoulder camera moves to Kavya’s phone side while keeping orbit,
    // zoom and the existing wall/ceiling sweep available during the check.
    let phone = near * s.phoneFraming
    let ground = QuarterSession.floor(at: anchor, layout: layout)
    // Move to the actual working side of the skeleton. The pelvis still
    // follows user input. Looking away eases out of the assisted angle.
    let forward = Pose(position:.zero,heading:s.yaw).forward
    let right = SIMD2(-forward.y,forward.x)
    let working = s.harbourRun.handling != nil ? simd_smoothstep(0,0.60,s.harbourRun.progress)
      : 1-simd_smoothstep(0,0.72,s.harbourRun.releaseAge)
    let trade = s.chaiExchange.map { $0.framing(s.time-$0.started) } ?? 0
    let facing = s.chaiExchange?.direction ?? s.scene.player.forward
    let action = max(working,trade)*(1-drive)*(1-phone)
      * simd_smoothstep(0.36,0.95,simd_dot(forward,facing))
    let angle = (trade>0 ? Float(0.93) : 0.73)*action
    let f = forward*cos(angle) + right*sin(angle)
    let shoulder = (near*0.225+0.25*phone)*(1-action)
    let shift = right*shoulder+facing*(0.39*action)
    let length = simd_length(shift)
    let clearance = FollowCamera.clearDistance(from:anchor,toward:anchor+shift,
                                               blockers:blockers,padding:0.15)
    let aim = anchor+shift*min(1,clearance/max(0.0001,length))
    let onFoot = 1.23 - 0.14 * near - 0.37 * s.crouch + 0.32 * phone
    let target = V3(
      aim.x, ground + (onFoot + s.jumpHeight * 0.68 - s.squat * 0.18) * (1 - drive) + drive, aim.y)
    let distance = ((3.45 - 0.71 * near - 2.10 * phone) * (1 - drive) + 6.6 * drive)
      * s.zoomScale * (1-(0.27-0.075*trade)*action)
    let pitch = min(1.07, s.pitch + 0.29 * phone + 0.085*action)
    let direction = V3(-f.x * cos(pitch), sin(pitch), -f.y * cos(pitch))
    let arm = FollowCamera.clearDistance(
      from: aim, toward: aim - f * distance * cos(pitch),
      blockers: drive == 1 ? layout.buildings : blockers, padding: 0.13)
    var eye = target + direction * max(0.12, arm / max(0.35, cos(pitch)))
    eye = FollowCamera.clearEye(
      anchor: aim, target: target, eye: eye, blockers: blockers,
      occluders: occluders)
    if action > 0, drive == 0, simd_distance_squared(car,aim)<81 {
      let axis = s.scene.car.forward
      let half = abs(axis)*2.18 + abs(SIMD2(-axis.y,axis.x))*0.90
      let y = QuarterSession.floor(at:car,layout:layout)
      if let volume = CameraOccluders.Volume(lower:[-half.x,0,-half.y],upper:[half.x,1.6,half.y]),
         let parked = CameraOccluders([volume],origin:[car.x,y,car.y]) {
        eye = FollowCamera.clearEye(anchor:aim,target:target,eye:eye,blockers:blockers,occluders:parked)
      }
    }
    if let room = InhabitedRooms.at(anchor), drive < 1 {
      eye = FollowCamera.clearEye(anchor:aim,target:target,eye:eye,blockers:room.furniture,occluders:occluders)
    }
    let shop = RegionalShops.sangam
    if simd_distance_squared(anchor,shop.outside) < 20*20,
       layout.interiors.values.contains(where: { $0.bounds == shop.interior.bounds }) {
      eye = FollowCamera.clearEye(anchor:aim,target:target,eye:eye,
        blockers:blockers,occluders:SangamStorefront.cameraOccluders)
    }
    if layout.footprint == RegionalAtlas.bounds,
       simd_distance_squared(anchor,SagarWorkShelter.center) < 20*20 {
      eye = FollowCamera.clearEye(anchor:aim,target:target,eye:eye,
        blockers:blockers,occluders:SagarWorkShelterView.cameraOccluders)
    }
    eye.y = max(ground + 0.20, eye.y)
    let storefront = RegionalAtlas.CoastMarket.front
    if eye.z <= storefront+1.92,
       let floor = RegionalAtlas.CoastMarket.floor(at:[eye.x,min(eye.z,storefront)]) {
      eye.y = min(eye.y,floor+2.32)
    }
    if KavyaBungalow.isLayout(layout), KavyaBungalow.house.contains([eye.x,eye.z]) {
      eye.y = min(QuarterSession.floor(at:[eye.x,eye.z]) + 2.75, eye.y)
    }
    if layout.interiors.values.contains(where: { $0.bounds.contains([eye.x, eye.z]) }) {
      let eyeXZ = SIMD2(eye.x,eye.z)
      let ceiling = InhabitedRooms.at(eyeXZ)?.clearHeight ?? 3.4
      eye.y = min(QuarterSession.floor(at:eyeXZ) + ceiling - 0.23, eye.y)
    }
    if layout.footprint == RegionalAtlas.bounds {
      eye = EasternGroves.clearEye(anchor:aim,target:target,eye:eye,blockers:blockers)
    }
    eye = s.avenue.trafficEye(anchor:aim,target:target,eye:eye,blockers:blockers)
    var lookTarget = target
    if let routine = s.activeHomeAction {
      // Keep the camera sweep anchored in the clear aisle while framing the
      // body on its cushion, mattress or water surface throughout entry/exit.
      lookTarget += s.homePoseOffset
      let length = simd_length(routine.poseOffset)
      let progress = length > 0 ? min(1, simd_length(s.homePoseOffset) / length) : 0
      switch routine {
      case .sleepBed: lookTarget.y -= 0.34 * progress
      case .sitBed, .sitSofa, .sitSofaRelaxed: lookTarget.y -= 0.20 * progress
      case .useToilet: lookTarget.y -= 0.20 * (s.hygieneReliefPlayback?.time ?? 0) / 2.4
      case .emergencyRelief: lookTarget.y -= 0.38 * (s.hygieneReliefPlayback?.time ?? 0) / 2.4
      default: break
      }
    }
    if phone > 0 {
      // Keep both the hand and face in frame as the player orbits the actor.
      // Only the look point moves here; the eye has passed the collision sweep.
      let forward = Pose(position: .zero, heading: s.facing).forward
      let hand = anchor + forward * 0.22 + SIMD2(-forward.y, forward.x) * 0.21
      lookTarget += (V3(hand.x, ground + 1.37, hand.y) - target) * phone
    }
    if simd_distance(eye, lookTarget) < 0.035 { eye = lookTarget + direction * 0.035 }
    return Self(eye: eye, target: lookTarget)
  }
}

enum QuarterDrawError: Error { case unavailable, resource, invalidPose, invalidAtmosphere, command, allocation }

/// Varsha's play pass shares the actor pose, opaque shadows and world depth before AEGIS's HDR resolve.
final class QuarterPlayRenderer {
  private static let regionalVisualsEnabled = ProcessInfo.processInfo.environment["MR_REGIONAL_VISUALS"] != "0"
  private static let regionalSurfaces = ProcessInfo.processInfo.environment["MR_GROUND_SURFACES"] != "0"
  private static let regionalExposureEnabled = ProcessInfo.processInfo.environment["MR_REGIONAL_EXPOSURE"] != "0"
  private static let regionalBloomForced = ProcessInfo.processInfo.environment["MR_REGIONAL_BLOOM"] == "1"
  private static func regionalLook(_ layout: StreetLayout) -> Bool {
    layout.footprint == RegionalAtlas.bounds && !RegionalAtlas.landscape
      && !TeaStudy.enabled && !DistrictStudy.enabled && !LivingStudy.enabled
      && regionalVisualsEnabled
  }

  enum RoadReflectionMode {
    case bounded, fullFrame, disabled
  }

  let device: any MTLDevice
  let queue: any MTLCommandQueue
  let masonryBudget: (textures: Int, logicalBytes: Int)
  private static func isSolidFinish(_ key: Int) -> Bool {
    switch QuarterStreetscape.Finish(rawValue: key) {
    case .plaster, .asphalt, .cement, .glazedTile, .shopFloor, .limeRender, .castConcrete, .firedBrick:
      return true
    default: return false
    }
  }

  // Only authored world draw lists can opt in. Foliage shares its bounded
  // wind warp across cheap color/depth and general paths; characters, liquids
  // and unknown tags keep the original transform.
  private static func isRigidWorldFinish(_ tag: Float) -> Bool {
    guard let key = Int(exactly: tag) else { return false }
    switch key {
    case 0...16, 20...22, 25...35, 41...43, 48, 51...57, 59...61, 63, 80, 81, 83, 87, 91, 95:
      return true
    default: return false
    }
  }

  var usesSolidShading: Bool { solidShading != nil }
  private let solidShading: (any MTLRenderPipelineState)?
  private let foregroundDepth: (any MTLRenderPipelineState)?
  private let marketVariants: MaterialPipelineVariants<any MTLRenderPipelineState>?
  private let districtVariants: MaterialPipelineVariants<any MTLRenderPipelineState>?
  private let rigPasses: (skin: any MTLRenderPipelineState, shadow: any MTLRenderPipelineState,
                          contact: any MTLRenderPipelineState, variants: MaterialPipelineVariants<any MTLRenderPipelineState>)?
  private let castVariants: MaterialPipelineVariants<any MTLRenderPipelineState>?
  private let districtExtraVariants: MaterialPipelineVariants<any MTLRenderPipelineState>?
  private struct RigidColorPipelines {
    let ordinary: any MTLRenderPipelineState
    let water: (any MTLRenderPipelineState)?
    let primary: MaterialPipelineVariants<any MTLRenderPipelineState>
    let extra: MaterialPipelineVariants<any MTLRenderPipelineState>?
  }
  private let rigidColorPasses: RigidColorPipelines?
  private let outdoorSurfaces: MaterialPipelineVariants<any MTLRenderPipelineState>?
  private let outdoorPortrait: (any MTLRenderPipelineState)?

  // Match teaRoomWeight's doorway and soffit, plus a conservative margin
  // for interpolation near the edge of the view. Missing data fails open.
  static func excludesTeaRoom(_ planes: StaticClipPlanes?, minimum: V4, maximum: V4) -> Bool {
    guard let planes, maximum.w > 0, minimum.w >= 0,
          let room = StaticClipBounds(minimum: V3(minimum.x,minimum.y,minimum.z),
                                      maximum: V3(maximum.x,maximum.y,maximum.z)),
          let padded = StaticClipBounds(minimum: room.minimum - V3(minimum.w+0.1,0.1,0.1),
                                        maximum: room.maximum + V3(repeating:0.1)) else { return false }
    return planes.excludes(padded)
  }
  private static let districtKeys: [Int32] = [
    QuarterStreetscape.Finish.distantLand, .regionalGround, .asphalt, .limeRender,
    .plaster, .cement, .painted, .shopFloor,
  ].map { Int32($0.rawValue) }
  // 0 = generic asset, 83 = textured asset, 94 = layered cast.
  private static let districtExtraKeys: [Int32] = [0, 4, 6, 7, 8, 9, 83, 94]

  private let opaqueShopShading: (any MTLRenderPipelineState)?
  private let shopShading: (any MTLRenderPipelineState)?
  private let shopGlass: (any MTLRenderPipelineState)?
  private let shading: any MTLRenderPipelineState
  private let showers: any MTLRenderPipelineState
  private struct RainShelter {
    let bounds: V4
    let ceiling: SIMD2<Float>
  }
  private let rainShelters: [RainShelter]
  private let glass: any MTLRenderPipelineState
  private let air: any MTLRenderPipelineState
  private let reflectedSky: HDRLightingLookupPass
  private let shadowPass: any MTLRenderPipelineState
  private let contactDepthPass: any MTLRenderPipelineState
  private let rigidDepthPasses: (shadow: any MTLRenderPipelineState, contact: any MTLRenderPipelineState)?
  private let contactOcclusion: ScreenSpaceContactOcclusionPass
  private let depthState: any MTLDepthStencilState
  private let readDepth: any MTLDepthStencilState
  private let resolve: ToneMapPass
  private let postFX: RegionalPostProcessing?
  private(set) var usedRegionalBloom = false
  private let teaHistory: TeaHistory?
  var teaPaired: Bool { teaHistory?.paired == true }
  private let shadow: any MTLTexture
  private let asyncEnabled = ProcessInfo.processInfo.environment["MR_SERIAL_SCENE"] != "1"
  private var scheduler: Metal4FrameScheduler?
  private(set) var submittedFrame: Metal4Frame?
  var schedulesScene: Bool { useMetal4Scene && asyncEnabled }
  private var sceneBackend: AnyObject?
  private(set) var metal4DepthCount = 0
  private(set) var metal4ColorCount = 0
  private(set) var metal4MirrorCount = 0
  var useMetal4Scene = false
  private let devPoses: any MTLBuffer
  private let devCount: Int
  private let roofCell: [PlayDraw]
  private var physicsCrate: [PlayDraw] = []
  private var bungalowDoorLeaf: [PlayDraw] = []
  private var bungalowFittings: [BungalowFitting: [PlayDraw]] = [:]
  private var hygienePuddle: [PlayDraw] = []
  private var bungalowSoloProps: [BungalowSoloProp: [PlayDraw]] = [:]
  private var bungalowCoupleProps: [BungalowCoupleVisual: [PlayDraw]] = [:]
  private var bungalowPhotoBacking: [PlayDraw] = []
  private var bungalowPhotoPlane: (any MTLBuffer)?
  private var bungalowPhotoTexture: (any MTLTexture)?
  private(set) var wardrobeUploadCount = 0
  private var cachedWardrobeKey: UUID?
  private var cachedWardrobeDraws: [PlayDraw] = []
  private let resident: [PlayDraw]
  private let apron: WalkingMesh
  private let complexion: any MTLTexture
  private struct WalkingMesh {
    let parts: [PlayDraw]
    let poses: any MTLBuffer
    let count: Int
  }
  private let regionalPeople: [WalkingMesh]
  private static let commuterStyles = (0..<CityCircuit.commuterCount).map {
    CityHouseholds.Style(id: "commuter.\($0)")
  }
  private static let marketStyles = RegionalResident.roster.indices.map {
    CityHouseholds.Style(id: "market.\($0)")
  }
  /// Each skin stream is local to its validated part's index buffer.
  /// The shared actor palette is sampled once for that actor's world pose,
  /// then reused by every part and render pass.
  private struct RegionalRigPart {
    let draws: [PlayDraw]
    let influences: any MTLBuffer
  }
  // Export slots 6 and 7 are the fitted sclera and textured iris. Parts
  // may split either surface, so measure both pivots over the whole rig.
  struct FittedEye {
    let pivot, axis: V3
  }

  static func fittedEyes(_ actor: RegionalSkinnedCast.Actor) -> [FittedEye] {
    // Negative and positive X sclera bounds, followed by iris bounds.
    var low = [V3](repeating: V3(repeating: .infinity), count: 4)
    var high = low.map { -$0 }
    for part in actor.parts {
      let mesh = part.binding.mesh
      for sub in mesh.submeshes where [6,7].contains(sub.material.rawValue) {
        let start = sub.material.rawValue == 6 ? 0 : 2
        for index in mesh.indices[sub.indexRange] {
          let p = mesh.vertices[Int(index)].position
          let i = start + (p.x < 0 ? 0 : 1)
          low[i] = simd_min(low[i],p)
          high[i] = simd_max(high[i],p)
        }
      }
    }
    var eyes = [FittedEye]()
    for side in 0...1 {
      let span = high[side] - low[side]
      let pivot = (low[side]+high[side])*0.5
      let ray = (low[side+2]+high[side+2])*0.5 - pivot
      guard span.min() > 0.008, span.max() < 0.05, ray.z > 0.005,
            simd_length(ray) < 0.025, simd_normalize(ray).z > 0.98 else { return [] }
      eyes.append(FittedEye(pivot:pivot,axis:simd_normalize(ray)))
    }
    return eyes
  }

  /// Apply the engine's concentric cornea and pigment fit once, before
  /// uploading the rig. Offsets are calibrated to the three packaged head
  /// meshes. Preserve original UVs, skin weights and all garment geometry.
  struct PortraitFit {
    let anatomy: PortraitAnatomy
    let shift: V3
    let compact: Bool
    let highSockets: Bool
    let leftAxis, rightAxis: V3
    var fittedLids: Bool { compact || highSockets }

    init?(eyes: [FittedEye], skin: String, hero: Bool) {
      guard eyes.count == 2 else { return nil }
      leftAxis = eyes[0].axis
      rightAxis = eyes[1].axis
      compact = skin == "kavya-photo" && !hero
      highSockets = skin == "idris-photo" && !hero
      if hero { shift = .zero }
      else if compact || highSockets { shift = [0,-0.0008,0.005] }
      else { shift = [0,0.0045,-0.004] }
      let left = eyes[0].pivot + shift, right = eyes[1].pivot + shift
      // The standard donors have measured lip seams but no jaw joint.
      // The opt-in head keeps its original neutral anatomy descriptor.
      let mouth = compact ? V3(0.001,1.4896,0.159) :
        highSockets ? V3(0.005,1.6026,0.170) : (left+right)*0.5 + V3(0,-0.067,0.014)
      guard let fit = PortraitAnatomy(negativeEye:left,positiveEye:right,
        globeRadius:hero ? 0.0118 : 0.0115,irisRadius:hero ? 0.0058 : 0.0052,
        lidHalfWidth:0.012,upperOpening:0.004,lowerOpening:0.0035,
        mouth:mouth,mouthHalfWidth:highSockets ? 0.027 : 0.024) else { return nil }
      anatomy = fit
    }

    // The compact face lost most of its eyelid loops during reduction.
    // Open the surviving rims toward AEGIS neutral margins, tapering to
    // zero at the corners and outside the socket. Keep the fine lids intact.
    func lid(_ source: SceneMesh.Vertex) -> SceneMesh.Vertex {
      guard fittedLids else { return source }
      let p = source.position
      let eye = anatomy.eye(for:p.x)
      let delta = p - eye
      let across = delta.x / anatomy.lidHalfWidth * (p.x < 0 ? -1 : 1)
      guard delta.z > 0, abs(delta.y) < 0.014,
            let margins = anatomy.lidMargins(positive:p.x > 0,across:across,pose:.neutral)
      else { return source }
      let margin = delta.y >= 0 ? margins.x : margins.y
      let falloff = max(0,1 - abs(delta.y)/0.014) * max(0,1 - across*across)
      let offset = V3(0,margin*falloff,-min(0.004,max(0,delta.z-0.012))*falloff)
      return .init(position:p+offset,normal:source.normal,uv:source.uv)
    }

    func vertex(_ source: SceneMesh.Vertex, iris: Bool) -> SceneMesh.Vertex? {
      let moved = SceneMesh.Vertex(position:source.position + shift,normal:source.normal,uv:source.uv)
      return anatomy.fitEye(moved,iris:iris)
    }
  }

  private struct RegionalRigActor {
    let bindRadius: Float
    let eyes: [FittedEye]
    let fittedLids: Bool
    let optics: RegionalRigPart?
    let blinkPhase: Float
    let parts: [RegionalRigPart]
    let motion: RegionalSkeletalMotion
    let jointCount: Int
    let seatOffset: V3?
  }
  private var regionalRigDraws: [String:RegionalRigActor] = [:]
  private(set) var sampledRegionalActorCount = 0
  private(set) var rejectedRegionalActorCount = 0
  private(set) var encodedEye: V3?
  private(set) var sampledSoles = false
  private var performerPack: VertexAnimationPack?
  private var performer: [WalkingMesh] = []
  var performerReady: Bool { !performer.isEmpty }

  private static func uploadPerformer(_ pack: VertexAnimationPack, device: any MTLDevice) throws -> [WalkingMesh] {
    func upload(_ bytes: Data) throws -> any MTLBuffer {
      guard let buffer = bytes.withUnsafeBytes({ device.makeBuffer(bytes:$0.baseAddress!,length:$0.count) })
      else { throw QuarterDrawError.allocation }
      return buffer
    }
    return try pack.parts.map { part in
      var vertices = [QuarterVertex]()
      vertices.reserveCapacity(part.vertexCount)
      for i in stride(from:0,to:part.surface.count,by:4) {
        let c = part.surface
        let color = V3(Float(c[i]),Float(c[i+1]),Float(c[i+2]))/255
        // Both position and normal come from the packed pose stream.
        var vertex = QuarterVertex(.zero,[0,1,0],[Float(c[i+3])/255,0],color)
        // Negative fabric coverage selects the legacy roughness heuristic.
        vertex.tint.w = -1
        if let layers = part.layerWeights {
          vertex.uv.y = Float(layers[i/2])/255
          vertex.tint.w = Float(layers[i/2+1])/255
        }
        vertices.append(vertex)
      }
      guard let vertex = device.makeBuffer(bytes:vertices,length:vertices.count*MemoryLayout<QuarterVertex>.stride)
      else { throw QuarterDrawError.allocation }
      let draw = PlayDraw(vertices:vertex,indices:try upload(part.indices),count:part.indices.count/2,
                          color:[1,1,1],surface:[0.6,0,94,1])
      return WalkingMesh(parts:[draw],poses:try upload(part.poses),count:part.vertexCount)
    }
  }
  private var bungalowNeighborOuterwear: [WalkingMesh] = []
  private let bungalowNeighborGreeting: [any MTLBuffer]
  private let elenaGreenDress: WalkingMesh?
  private let elenaGreenDressGreeting: (any MTLBuffer)?
  private let photoIdris: WalkingMesh?
  private let photoKavyaGreeting: (any MTLBuffer)?
  private let photoIdrisGreeting: (any MTLBuffer)?
  private var photoKavyaPhone: (any MTLBuffer)?
  private var phonePropSkin: (any MTLBuffer)?
  private var phoneProp: [PlayDraw] = []
  private let pedestrians: [[WalkingMesh]]
  private let outfitPoses: any MTLBuffer
  private let outfitCount: Int
  private var nearActor: [PlayDraw] = []
  private var outfit: [PlayDraw] = []
  private let poseBuffer: any MTLBuffer
  private let poseCount: Int
  private(set) var sampledSkeletalJointCount = 0
  private var skeletalPlayer: KavyaSkeletalPlayer?
  private var skeletalInfluences: (any MTLBuffer)?
  private var homePlayer: KavyaHomePlayer?
  private var homeIndices: (any MTLBuffer)?
  private var homeVertices: (any MTLBuffer)?
  private var homeClips: [String: any MTLBuffer] = [:]
  private var homeSkinTextures: [any MTLTexture] = []
  static func availableHomeExpression(social: String?, manual: String?, available: (String) -> Bool) -> String? {
    if let social, available(social) { return social }
    if let manual, available(manual) { return manual }
    return nil
  }
  private(set) var sampledHomeClip: String?
  private(set) var sampledHomeFaceClip: String?
  private(set) var sampledHomeGaitClip: String?
  func supportsHomeClip(_ name: String) -> Bool { homeClips[name] != nil }
  var supportsHomeBookPickup: Bool {
    guard let player = homePlayer else { return false }
    let required = ["bookReach","gripCup","idle","walk","jog","run","sprint","back","left","right","crouch","squat","jump","jumpHigh"]
    return required.allSatisfy { name in
      guard homeClips[name] != nil, let sample = player.sample(clip:name,time:0), sample.clip == name else { return false }
      return player.handPosition(for:sample,right:true) != nil
    }
  }
  var supportsHomeWardrobe: Bool { homePlayer?.parts.contains(where: { $0.layer != nil }) ?? false }
  var supportedHomeVariants: Set<String> {
    Set(homePlayer?.parts.compactMap(\.variant) ?? [])
  }
  func supportsHomeLayer(_ layer: BungalowAppearance.Layer) -> Bool {
    homePlayer?.parts.contains(where: { $0.layer == layer }) ?? false
  }
  func supportsHomeExpression(_ expression: BungalowAppearance.Expression) -> Bool {
    guard homePlayer != nil else { return false }
    return expression.clip.map { homeClips[$0] != nil } ?? true
  }
  private let footContact: QuarterFootContact
  private let lookRig: QuarterLookRig
  private let bodyLegWeights: any MTLBuffer
  private let outfitLegWeights: any MTLBuffer
  private let skinDetail: (any MTLTexture)?
  private let white: any MTLTexture
  private var finishes: SurfaceRecipe.Palette?
  private static let finishNames = ["market-wood","market-stone"]

  func reloadFinishes(from folder: URL) throws -> Bool {
    guard finishes != nil else { return false }
    let files = Self.finishNames.map { folder.appendingPathComponent($0+".json") }
    guard try finishes?.reload(files:files) == true else { return false }
    teaHistory?.reset()
    return true
  }

  private let roofField: (any MTLTexture)?
  private var citySky: (any MTLTexture)?
  private let arcadeSurfaces: RegionalArcadeSurfaces?
  private let marketMineral: any MTLTexture
  private let bedroomDetail: any MTLTexture
  private let cityMaterials: [QuarterStreetscape.Finish: MTLTexture]
  private let plaster: any MTLTexture
  private let roughness: any MTLTexture
  private let teaDaylight: TeaDaylightTextures
  let teaDaylightSetupMilliseconds: Double
  private let asphaltNormal: any MTLTexture
  private let terrainNormal: any MTLTexture
  private let gardenHorizon: (any MTLTexture)?
  private let bungalowLawnNormal: (any MTLTexture)?
  private let sangamTerrazzoNormal: any MTLTexture
  private let apartmentRooms: any MTLTexture
  private let reflectedFacades: [QuarterStreetscape.ReflectedFacade]
  private struct Targets {
    let hdr: any MTLTexture
    let depth: any MTLTexture
  }
  private var nativeTargets: Targets?
  private var spatialTargets: Targets?
  private var nativeReflectionTargets: Targets?
  private var spatialReflectionTargets: Targets?
  private struct ContactTargets {
    let depth: any MTLTexture
    let visibility: any MTLTexture
  }
  private var nativeContactTargets: ContactTargets?
  private var spatialContactTargets: ContactTargets?
  private var bungalowTeaProps: [BungalowTeaVisual: [PlayDraw]] = [:]
  private var bungalowTree: [PlayDraw] = []
  private var bungalowTreeInstances: [(model: simd_float4x4, center: V3, radius: Float)] = []
  private var district: [PlayDraw] = [], avatar: [PlayDraw] = [], body: [PlayDraw] = [], steeringWheel: [PlayDraw] = [],
    door: [PlayDraw] = [], wheels: [PlayDraw] = []
  // Parked vehicles are fixed in world space. Test the complete render
  // geometry once per pass, including the mirrored wheels. Collision boxes
  // deliberately omit trim and cannot serve as visibility bounds.
  static func parkedBounds(body:SceneMesh,model:simd_float4x4,wheel:SceneMesh,
                           wheels:[simd_float4x4]) -> StaticClipBounds? {
    var lo = V3(repeating:.infinity), hi = -lo
    func include(_ mesh:SceneMesh, _ transform:simd_float4x4) -> Bool {
      for vertex in mesh.vertices {
        let p = transform * V4(vertex.position,1)
        guard p.x.isFinite,p.y.isFinite,p.z.isFinite,p.w == 1 else { return false }
        let point = V3(p.x,p.y,p.z)
        lo = simd_min(lo,point)
        hi = simd_max(hi,point)
      }
      return true
    }
    guard include(body,model) else { return nil }
    for transform in wheels where !include(wheel,transform) { return nil }
    // Pad for fused GPU arithmetic near the edge of a world-space draw.
    return StaticClipBounds(minimum:lo-0.02,maximum:hi+0.02)
  }

  private struct ParkedVehicleDraws {
    let bounds: StaticClipBounds?
    let body, wheel: [PlayDraw]
    let transform: simd_float4x4
    let wheelTransforms: [simd_float4x4]
    let sector: RegionalAtlas.Sector
  }
  private var parkedVehicles: [ParkedVehicleDraws] = []
  private var furnishedRooms: [String: [PlayDraw]] = [:]
  private var patilBlind: [PlayDraw] = []
  private var nearbyFurnishings: [PlayDraw] = []
  private var furnishingCell: SIMD2<Int>?
  private var activeSectors = RegionalGroundWindow<[PlayDraw]>()
  private lazy var groundAhead: RegionalGroundAhead? = {
    guard layout.footprint == RegionalAtlas.bounds, !RegionalAtlas.rebuilt,
          ProcessInfo.processInfo.environment["MR_GROUND_AHEAD"] != "0" else { return nil }
    return RegionalGroundAhead(device:device)
  }()
  func discardGroundPreview() { groundAhead?.discard() }
  var groundSurvey: (RegionalGroundAhead.Receipt, ResourceResidencyBudgetSnapshot)? {
    guard let ahead = groundAhead else { return nil }
    return (ahead.receipt,ahead.usage)
  }
  private var standardTerrainWindow = V4.zero
  private(set) var sectorAnchor: SIMD2<Int>?
  private var regionalDraws: [PlayDraw] = []
  private struct LaunchDraws {
    let hull: [PlayDraw]
    let hullBounds: StaticClipBounds?
    let lines: [(HarbourRun.Line, [PlayDraw], StaticClipBounds?)]
    let link: [PlayDraw]
  }
  private static let clipLaunch = continuousTerrain && ProcessInfo.processInfo.environment["MR_LAUNCH_CULLING"] != "0"

  // Only these finishes follow the model matrix without vertex animation.
  // Hull vertices are local, attached lines are already in world space.
  static func launchBounds(_ kit: QuarterStreetscape) -> StaticClipBounds? {
    var lo = V3(repeating: .infinity), hi = -lo
    for (finish, vertices) in kit.batches {
      switch finish {
      case .painted, .metal, .wood, .window, .cabinGlass: break
      default: return nil
      }
      for vertex in vertices {
        let p = V3(vertex.p.x,vertex.p.y,vertex.p.z)
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { return nil }
        lo = simd_min(lo,p)
        hi = simd_max(hi,p)
      }
    }
    // Cover float cancellation between the CPU and GPU at harbour coordinates.
    return StaticClipBounds(minimum:lo-0.02,maximum:hi+0.02)
  }

  private var launchDraws: LaunchDraws?
  private var chaiFlask: [PlayDraw] = []
  private var boxes = [StaticDrawCullingPass.Box]()
  private lazy var gpuCulling = Self.gpuRegion ? try? StaticDrawCullingPass(device:device) : nil
  private(set) var indirectPasses = 0
  private var lodArguments: (any MTLBuffer)?
  private(set) var lodReducedDraws = 0
  private(set) var lodSavedVertices = 0

  // Survey only, after the command completes and before preparing the next view.
  func collectLODCounts() {
    guard let args = lodArguments else { return }
    lodArguments = nil
    for draw in regionalDraws {
      guard let index = draw.indirectIndex, let coarse = draw.coarseCount else { continue }
      let value = args.contents().load(fromByteOffset:index * StaticDrawCullingPass.stride,
                                       as:MTLDrawPrimitivesIndirectArguments.self)
      if value.instanceCount == 1 && Int(value.vertexCount) == coarse {
        lodReducedDraws += 1
        lodSavedVertices += draw.count - coarse
      }
    }
  }
  private var landmarkCasters: [PlayDraw] = []
  private var ridgeDraws: [PlayDraw] = []
  var regionalBudget: (sectors: Int, bytes: Int, rocks: Int, rockTextureBytes: Int) {
    let rocks = outcrop?.budget
    let ground = regionalDraws.reduce(0) { $0 + $1.vertices.length } +
      ridgeDraws.reduce(0) { $0 + $1.vertices.length + ($1.indices?.length ?? 0) }
    return (activeSectors.count, ground + (rocks?.bytes ?? 0), rocks?.instances ?? 0, rocks?.textureBytes ?? 0)
  }
  private let layout: StreetLayout
  private let outcrop: KesarRockRenderer?
  private let passOccluders: CameraOccluders
  private let occluders: CameraOccluders

  init(
    layout: StreetLayout, art: SceneMesh, appearance: QuarterAppearance, occluders: CameraOccluders,
    homePackDirectory: URL? = nil
  ) throws {
    self.layout = layout
    if RegionalAtlas.CoastMarket.surfaceStudy && layout.footprint == RegionalAtlas.bounds {
      finishes = try SurfaceRecipe.Palette(files: Self.finishNames.map {
        try DistrictDecoration.quarterResource($0,extension:"json")
      })
    }
    let awning = try DistrictDecoration.roomAwningCameraVolume(for: DistrictDecoration.roomAwning())
    rainShelters =
      layout.interiors.sorted { $0.key < $1.key }.map {
        let b = $0.value.bounds
        let center = (b.lower+b.upper)/2
        let ceiling = QuarterSession.floor(at:center) + (InhabitedRooms.at(center)?.clearHeight ?? 3.4)
        return RainShelter(bounds:V4(b.lower.x,b.lower.y,b.upper.x,b.upper.y),ceiling:SIMD2(repeating:ceiling))
      } + [RainShelter(bounds:V4(awning.lower.x,awning.lower.z,awning.upper.x,awning.upper.z),ceiling:SIMD2(repeating:awning.upper.y))] + RegionalShops.shops.compactMap { shop in
        guard layout.interiors.values.contains(where: { $0.bounds == shop.interior.bounds }) else { return nil }
        let b = SangamStorefront.canopyBounds(shop)
        return RainShelter(bounds:V4(b.lower.x,b.lower.y,b.upper.x,b.upper.y),
          ceiling:[shop.floorY+SangamStorefront.outerCanopyHeight,
                   shop.floorY+SangamStorefront.innerCanopyHeight])
      } + (layout.footprint == RegionalAtlas.bounds ? [
        RainShelter(bounds:V4(SagarWorkShelter.roof.lower.x,SagarWorkShelter.roof.lower.y,
                              SagarWorkShelter.roof.upper.x,SagarWorkShelter.roof.upper.y),
                    ceiling:[SagarWorkShelter.lowRoof,SagarWorkShelter.highRoof])
      ] : []) + (KavyaBungalow.isLayout(layout) ? [
        RainShelter(bounds: V4(KavyaBungalow.house.lower.x, KavyaBungalow.house.lower.y,
                               KavyaBungalow.house.upper.x, KavyaBungalow.house.upper.y),
                    ceiling: SIMD2(repeating: 3.0)),
        RainShelter(bounds: V4(KavyaBungalow.verandaRoof.lower.x, KavyaBungalow.verandaRoof.lower.y,
                               KavyaBungalow.verandaRoof.upper.x, KavyaBungalow.verandaRoof.upper.y),
                    ceiling: SIMD2(repeating: KavyaBungalow.verandaRoofTop))
      ] : [])
    self.occluders = occluders
    guard let dev = MTLCreateSystemDefaultDevice(), let queue = dev.makeCommandQueue() else {
      throw QuarterDrawError.unavailable
    }
    self.device = dev
    self.queue = queue
    let daylightStart = ProcessInfo.processInfo.systemUptime
    teaDaylight = try TeaDaylightTextures(field: VarshaTeaDaylight.load(layout: layout), device: dev)
    teaDaylightSetupMilliseconds = (ProcessInfo.processInfo.systemUptime - daylightStart) * 1000
    if Self.regionalLook(layout), let exposure = ToneMapPass.Exposure(stops: -0.12) {
      // Use the new scene-referred AgX display transform for the ordinary
      // regional game. Keep a matched neutral reference for optical QA.
      let flags = ProcessInfo.processInfo.environment
      resolve = try ToneMapPass(device:dev,style:flags["MR_REGIONAL_AGX"] == "0"
        ? .pbrNeutral(exposure:exposure) : .agx(exposure:exposure))
    } else if LivingStudy.enabled, let exposure = ToneMapPass.Exposure(stops:0) {
      resolve = try ToneMapPass(device:dev,style:.pbrNeutral(exposure:exposure))
    } else {
      resolve = try ToneMapPass(device: dev)
    }
    if Self.regionalLook(layout), ProcessInfo.processInfo.environment["MR_REGIONAL_BLOOM"] != "0" {
      do { postFX = try RegionalPostProcessing(device:dev) }
      catch { postFX = nil; print("Regional HDR bloom unavailable; using normal display resolve.") }
    } else { postFX = nil }
    let library = try QuarterShader.makeLibrary(dev)
    teaHistory = (TeaHistory.requested || RegionalAtlas.CoastMarket.showcase) ? TeaHistory(library) : nil
    guard let skyKernel = library.makeFunction(name:"quarterReflectedSky") else { throw QuarterDrawError.resource }
    reflectedSky = try HDRLightingLookupPass(queue:queue,kernel:skyKernel,width:512,height:128,
                                             maximumTextureBytes:512 * 1024)
    func pipeline(_ vertex: String, _ fragment: String?, blend: Bool = false, solid: Bool = false, shops: Bool = false, finish: Int32? = nil, outdoor: Bool = false) throws
      -> any MTLRenderPipelineState
    {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = library.makeFunction(name: vertex)
      d.depthAttachmentPixelFormat = .depth32Float
      if let fragment {
        if fragment == "quarterSurface" {
          let values = MTLFunctionConstantValues()
          if var key = finish {
            values.setConstantValue(&key, type: .int, index: 4)
          }
          var localLighting = shops
          values.setConstantValue(&localLighting, type: .bool, index: 1)
          var fibers = shops && RegionalAtlas.CoastMarket.silkStudy
          values.setConstantValue(&fibers, type: .bool, index: 2)
          var surfaces = shops && RegionalAtlas.CoastMarket.surfaceStudy
          values.setConstantValue(&surfaces, type: .bool, index: 3)
          var cutouts = !solid
          values.setConstantValue(&cutouts, type: .bool, index: 0)
          // Only the ordinary regional route guarantees these optional study
          // flags off. Keep alternate layouts and study modes fully general.
          var plain = layout.footprint == RegionalAtlas.bounds && !RegionalAtlas.rebuilt
            && !RegionalAtlas.landscape && !TeaStudy.enabled && !DistrictStudy.enabled
            && !LivingStudy.enabled && ProcessInfo.processInfo.environment["MR_ORDINARY_SHADER"] != "0"
          values.setConstantValue(&plain, type: .bool, index: 5)
          if outdoor && plain {
            var skipRoom = true
            values.setConstantValue(&skipRoom, type: .bool, index: 7)
          }
          // The standard horizon is masked a whole triangle at a time in
          // both vertex paths. Preserve the generic fragment guard elsewhere.
          if plain && Self.continuousTerrain && finish == Int32(QuarterStreetscape.Finish.distantLand.rawValue) {
            var masked = true
            values.setConstantValue(&masked,type:.bool,index:6)
          }
          d.fragmentFunction = try library.makeFunction(name: fragment, constantValues: values)
        } else {
          d.fragmentFunction = library.makeFunction(name: fragment)
        }
        d.colorAttachments[0].pixelFormat = ToneMapPass.sceneFormat
        if blend {
          let c = d.colorAttachments[0]!
          c.isBlendingEnabled = true
          c.sourceRGBBlendFactor = .sourceAlpha
          c.destinationRGBBlendFactor = .oneMinusSourceAlpha
        }
      }
      if fragment == nil && vertex == "quarterVertex" && shops {
        d.colorAttachments[0].pixelFormat = ToneMapPass.sceneFormat
        d.colorAttachments[0].writeMask = []
      }
      return try dev.makeRenderPipelineState(descriptor: d)
    }
    if RegionalAtlas.CoastMarket.showcase && layout.footprint == RegionalAtlas.bounds {
      shopShading = try pipeline("quarterVertex", "quarterSurface", shops: true)
      shopGlass = try pipeline("quarterVertex", "quarterSurface", blend: true, shops: true)
      // Same market, fibre and surface constants. Remove the discard path only
      // for known opaque finishes. Keep the unified pipeline for comparison.
      let specialize = RegionalAtlas.landscape &&
        ProcessInfo.processInfo.environment["MR_REGION_SHADING"] != "unified"
      opaqueShopShading = specialize
        ? try? pipeline("quarterVertex", "quarterSurface", solid: true, shops: true) : nil
      if specialize && ProcessInfo.processInfo.environment["MR_HDR_VARIANTS"] == "1" {
        let finishes: [QuarterStreetscape.Finish] = [.asphalt, .limeRender]
        let variants = try MaterialPipelineVariants<any MTLRenderPipelineState>(
          keys: finishes.map { Int32($0.rawValue) }
        ) { key in
          try pipeline("quarterVertex", "quarterSurface", solid: Self.isSolidFinish(Int(key)), shops: true, finish: key)
        }
        print("Market HDR variants ready", finishes.count - variants.unavailable.count, "unavailable", variants.unavailable)
        foregroundDepth = try? pipeline("quarterVertex", nil, shops: true)
        marketVariants = variants
      } else {
        foregroundDepth = nil
        marketVariants = nil
      }
    } else {
      foregroundDepth = nil
      marketVariants = nil
      opaqueShopShading = nil
      shopShading = nil
      shopGlass = nil
    }
    // The district's large opaque surfaces cover most pixels. A fixed material
    // tag lets Metal eliminate unrelated branches and discard sites without
    // changing material equations, visibility, draw order, or resolution.
    // Unknown tags, failures and the market's distinct shader keep their
    // established pipelines. Disable only for matched performance comparisons.
    if layout.footprint == RegionalAtlas.bounds && !RegionalAtlas.landscape
       && ProcessInfo.processInfo.environment["MR_DISTRICT_VARIANTS"] != "0" {
      let keys = Self.districtKeys
      districtVariants = try MaterialPipelineVariants(keys: keys) { key in
        try pipeline("quarterVertex", "quarterSurface", finish: key)
      }
      print("District HDR variants ready", keys.count - (districtVariants?.unavailable.count ?? keys.count))
      if ProcessInfo.processInfo.environment["MR_DISTRICT_EXTRA_VARIANTS"] != "0" {
        // A second bounded set covers the common imported material tags.
        let tags = Self.districtExtraKeys
        districtExtraVariants = try MaterialPipelineVariants(keys: tags) { key in
          try pipeline("quarterVertex", "quarterSurface", finish: key)
        }
        print("Extra district HDR variants ready", tags.count - (districtExtraVariants?.unavailable.count ?? tags.count))
      } else { districtExtraVariants = nil }
    } else { districtVariants = nil; districtExtraVariants = nil }
    // Keep skin on the general pipeline for stable facial shading during
    // gaze changes. Hair and clothing retain their original cutouts.
    if districtVariants != nil, ProcessInfo.processInfo.environment["MR_CAST_VARIANTS"] != "0" {
      castVariants = try MaterialPipelineVariants(keys: [38, 45]) { key in
        try pipeline("quarterVertex", "quarterSurface", finish: key)
      }
      print("Cast HDR variants ready", 2 - (castVariants?.unavailable.count ?? 2))
    } else { castVariants = nil }
    // Use the same material and deformation functions without the legacy
    // pose streams and subdivision path on fitted regional draws.
    if castVariants != nil, ProcessInfo.processInfo.environment["MR_RIG_VERTEX"] != "0",
       let skin = try? pipeline("quarterRigVertex", "quarterSurface"),
       let shadow = try? pipeline("quarterRigShadow", nil),
       let contact = try? pipeline("quarterRigContact", nil) {
      let body = Self.continuousTerrain && ProcessInfo.processInfo.environment["MR_BODY_VARIANT"] != "0"
      let variants = try MaterialPipelineVariants(keys:body ? [0,38,40,45,83] : [0,38,45,83]) { key in
        try pipeline("quarterRigVertex","quarterSurface",finish:key)
      }
      if Self.traceCity { print("Body skin variant ready", variants[40] != nil) }
      rigPasses = (skin,shadow,contact,variants)
    } else { rigPasses = nil }
    if districtVariants != nil, ProcessInfo.processInfo.environment["MR_RIGID_COLOR"] != "0",
       let ordinary = try? pipeline("quarterRigidVertex", "quarterSurface") {
      // Use the same fragment specialization keys and equations. An unavailable
      // rigid pipeline falls back to its already qualified skinned variant.
      let primary = try MaterialPipelineVariants(keys: Self.districtKeys) { key in
        try pipeline("quarterRigidVertex", "quarterSurface", finish: key)
      }
      // Layered cast (94) never uses the rigid pass. Spend its free slot
      // on the slab covering the harbour handoff, keeping the same shader
      // equations and the ordinary pipeline if specialization fails.
      var extraKeys = Self.districtExtraKeys.filter { Self.isRigidWorldFinish(Float($0)) }
      if Self.continuousTerrain && ProcessInfo.processInfo.environment["MR_QUAY_VARIANT"] != "0" {
        extraKeys.append(Int32(QuarterStreetscape.Finish.quaySlab.rawValue))
      }
      let extra = districtExtraVariants != nil
        ? try MaterialPipelineVariants<any MTLRenderPipelineState>(keys: extraKeys) { key in
          try pipeline("quarterRigidVertex", "quarterSurface", finish: key)
        } : nil
      // The harbour surface uses the full water shader, including reflections.
      // Compile once at load and fall back to the ordinary draw on failure.
      let water = Self.continuousTerrain && ProcessInfo.processInfo.environment["MR_WATER_VARIANT"] != "0"
        ? try? pipeline("quarterRigidVertex","quarterSurface",finish:Int32(QuarterStreetscape.Finish.harbourWater.rawValue))
        : nil
      if Self.traceCity { print("Harbour water variant ready", water != nil) }
      rigidColorPasses = RigidColorPipelines(ordinary:ordinary,water:water,primary:primary,extra:extra)
      print("Rigid world HDR variants ready", Self.districtKeys.count - primary.unavailable.count + (extra.map { extraKeys.count - $0.unavailable.count } ?? 0))
    } else { rigidColorPasses = nil }
    // The small fitted face uses the same skin equations as the general
    // shader. Specialize only its fixed finish, outside the indoor lights.
    if rigPasses != nil, Self.continuousTerrain, Self.cityVisibility(layout),
       ProcessInfo.processInfo.environment["MR_OUTDOOR_PORTRAIT"] != "0" {
      outdoorPortrait = try? pipeline("quarterRigVertex","quarterSurface",finish:40,outdoor:true)
      if Self.traceCity { print("Outdoor portrait ready", outdoorPortrait != nil) }
    } else { outdoorPortrait = nil }
    if let rigid = rigidColorPasses, Self.continuousTerrain, Self.cityVisibility(layout),
       ProcessInfo.processInfo.environment["MR_OUTDOOR_SURFACES"] == "1" {
      var finishes: [QuarterStreetscape.Finish] = [.regionalGround,.asphalt,.cement,.distantLand]
      if rigid.extra?[Float(QuarterStreetscape.Finish.quaySlab.rawValue)] != nil { finishes.append(.quaySlab) }
      if rigid.water != nil { finishes.append(.harbourWater) }
      outdoorSurfaces = try MaterialPipelineVariants(keys: finishes.map { Int32($0.rawValue) }) { key in
        try pipeline("quarterRigidVertex","quarterSurface",finish:key,outdoor:true)
      }
      if Self.traceCity { print("Outdoor surfaces ready", finishes.count - (outdoorSurfaces?.unavailable.count ?? finishes.count)) }
    } else { outdoorSurfaces = nil }
    showers = try pipeline("quarterRain", "rainDrop", blend: true)
    solidShading = TeaStudy.enabled ? try? pipeline("quarterVertex", "quarterSurface", solid: true) : nil
    shading = try pipeline("quarterVertex", "quarterSurface")
    glass = try pipeline("quarterVertex", "quarterSurface", blend: true)
    air = try pipeline("quarterSky", "quarterAir")
    shadowPass = try pipeline("quarterShadow", nil)
    contactDepthPass = try pipeline("quarterContactDepth", nil)
    if layout.footprint == RegionalAtlas.bounds && !RegionalAtlas.landscape
       && ProcessInfo.processInfo.environment["MR_RIGID_DEPTH"] != "0",
       let rigidShadow = try? pipeline("quarterRigidShadow", nil),
       let rigidContact = try? pipeline("quarterRigidContactDepth", nil) {
      rigidDepthPasses = (rigidShadow, rigidContact)
    } else { rigidDepthPasses = nil }

    if layout.footprint == RegionalAtlas.bounds {
      passOccluders = try KesarRockRenderer.cameraOccluders()
      outcrop = try KesarRockRenderer(device: dev, color: pipeline("quarterRockVertex", "quarterSurface"),
                                     depth: pipeline("quarterRockDepth", nil))
    } else { outcrop = nil; passOccluders = .empty }
    contactOcclusion = try ScreenSpaceContactOcclusionPass(device: dev)
    let ds = MTLDepthStencilDescriptor()
    ds.depthCompareFunction = .lessEqual
    ds.isDepthWriteEnabled = true
    guard let depthState = dev.makeDepthStencilState(descriptor: ds) else {
      throw QuarterDrawError.resource
    }
    self.depthState = depthState
    ds.isDepthWriteEnabled = false
    guard let read = dev.makeDepthStencilState(descriptor: ds) else {
      throw QuarterDrawError.resource
    }
    readDepth = read
    func texture<Bytes: ContiguousBytes>(_ w: Int, _ h: Int, _ bytes: Bytes, _ srgb: Bool) throws -> any MTLTexture {
      try quarterTexture(w, h, bytes, srgb, device: dev, queue: queue)
    }
    white = try texture(1, 1, [UInt8](repeating: 255, count: 4), true)
    let useMarket = RegionalAtlas.CoastMarket.showcase && layout.footprint == RegionalAtlas.bounds
    roofField = useMarket && RegionalAtlas.landscape && dev.hasUnifiedMemory
      ? RegionalRoofField.region().texture(dev) : nil
    if useMarket && RegionalAtlas.landscape && dev.hasUnifiedMemory &&
        RegionalArcadeSurfaces.fits(dev.recommendedMaxWorkingSetSize) &&
        ProcessInfo.processInfo.environment["MR_ARCADE_SURFACES"] != "baseline" {
      do {
        arcadeSurfaces = try RegionalArcadeSurfaces(device:dev, queue:queue)
        print("Arcade surfaces · two pairs · \(RegionalArcadeSurfaces.bytes) logical bytes")
      } catch {
        arcadeSurfaces = nil
        print("Arcade maps unavailable · retaining regional materials")
      }
    } else { arcadeSurfaces = nil }
    let marketMips = (useMarket && RegionalAtlas.landscape && dev.hasUnifiedMemory)
      ? MarketMipPlan(mode: ProcessInfo.processInfo.environment["MR_MARKET_MIPS"],
                      recommendedBytes: dev.recommendedMaxWorkingSetSize) : nil
    if useMarket {
      let mineral = try DistrictDecoration.quarterRaster("market-mineral", size: MarketMipPlan.mineralEdge)
      if let marketMips {
        marketMineral = try marketMips.mineralTexture(device: dev, rgba: mineral)
        print("Market textures · source level \(marketMips.residency.firstLevel) · \(marketMips.residency.logicalByteCount) logical bytes")
      } else {
        marketMineral = try texture(MarketMipPlan.mineralEdge, MarketMipPlan.mineralEdge, mineral, false)
      }
    } else { marketMineral = white }
    // Build the bounded scene once; bake only its masonry finishes. Lime is
    // also sampled by the plaster shader, even when no lime batch is present.
    let bungalowKit = KavyaBungalow.isLayout(layout) ? QuarterStreetscape.bungalow() : nil
    // The opt-in baseline keeps the original complete set for matched QA.
    let baseline = ProcessInfo.processInfo.environment["MONSOON_BUNGALOW_ALL_MASONRY"] == "1"
    let requiredMasonry = baseline ? nil : bungalowKit.map { Set($0.batches.keys).union([.limeRender]) }
    var materials = try CityMaterials.bake(device: dev, queue: queue, library: library,
                                          requiredFinishes: requiredMasonry, market: marketMips)
    let masonryMaps = Array(materials.values)
    let logicalBytes = masonryMaps.reduce(0) { total, map in
      total + (0..<map.mipmapLevelCount).reduce(0) { bytes, level in
        bytes + max(1, map.width >> level) * max(1, map.height >> level)
      }
    }
    masonryBudget = (masonryMaps.count, logicalBytes)
    materials[.asphalt] = try texture(1024, 1024, DistrictDecoration.quarterRaster("asphalt-color-roughness", size: 1024), true)
    if KavyaBungalow.isLayout(layout) {
      gardenHorizon = try texture(1024,1024,DistrictDecoration.quarterRaster("bungalow-garden-horizon", size:1024), true)
      materials[.bungalowLawn] = try texture(1024,1024,DistrictDecoration.quarterRaster("bungalow-lawn-color-ao", size:1024), true)
      bungalowLawnNormal = try texture(1024,1024,DistrictDecoration.quarterRaster("bungalow-lawn-normal-roughness", size:1024), false)
      bedroomDetail = try texture(512,512,DistrictDecoration.quarterRaster("bedroom-material-detail", size:512), false)
      materials[.gardenUnderstory] = try texture(256,256,DistrictDecoration.quarterRaster("bedroom-understory", size:256), true)
      materials[.bedroomPrint] = try texture(128,128,DistrictDecoration.quarterRaster("bedroom-landscape-print", size:128), true)
      materials[.bedroomThrow] = try texture(256,256,DistrictDecoration.quarterRaster("bedroom-olive-weave", size:256), true)
      materials[.gardenSpray] = try texture(256,256,DistrictDecoration.quarterRaster("bedroom-garden-spray", size:256), true)
      materials[.treeLeaves] = try texture(1024,1024,DistrictDecoration.quarterRaster("bungalow-tree-leaves", size:1024), true)
      materials[.treeTrunk] = try texture(1024,1024,DistrictDecoration.quarterRaster("bungalow-tree-trunk", size:1024), true)
      // These regional surfaces are not present in the bungalow mesh.
      materials[.regionalGround] = white
      terrainNormal = white
      materials[.sangamTerrazzo] = white
      sangamTerrazzoNormal = white
    } else {
      gardenHorizon = nil
      if layout.footprint == RegionalAtlas.bounds && !RegionalAtlas.rebuilt {
        materials[.coastalBough] = try texture(256,256,
            DistrictDecoration.quarterRaster("bedroom-garden-spray", size:256), true)
      }
      // The public field uses the same original metric turf maps as the
      // garden, with its own colour tint. Keep small fixtures map-free.
      if layout.footprint == RegionalAtlas.bounds || layout.buildings.count > 25 {
        materials[.bungalowLawn] = try texture(1024,1024,
          DistrictDecoration.quarterRaster("bungalow-lawn-color-ao", size:1024), true)
        bungalowLawnNormal = try texture(1024,1024,
          DistrictDecoration.quarterRaster("bungalow-lawn-normal-roughness", size:1024), false)
      } else { bungalowLawnNormal = nil }
      bedroomDetail = white
      materials[.regionalGround] = try texture(1024, 1024, DistrictDecoration.quarterRaster("terrain-rock-color-roughness", size: 1024), true)
      terrainNormal = try texture(1024, 1024, DistrictDecoration.quarterRaster("terrain-rock-normal", size: 1024), false)
      materials[.sangamTerrazzo] = try texture(512, 512,
        DistrictDecoration.quarterRaster("sangam-terrazzo-color-ao", size: 512), true)
      sangamTerrazzoNormal = try texture(512, 512,
        DistrictDecoration.quarterRaster("sangam-terrazzo-normal-roughness", size: 512), false)
    }
    if RegionalAtlas.CoastMarket.silkStudy && layout.footprint == RegionalAtlas.bounds {
      materials[.brocade] = try texture(1024,1024,DistrictDecoration.quarterRaster("silk-brocade",size:1024),false)
      if RegionalAtlas.landscape {
        materials[.silkFascia] = try texture(1024,1024,DistrictDecoration.quarterRaster("arcade-signs",size:1024),true)
      } else {
        materials[.silkFascia] = try texture(512,512,DistrictDecoration.quarterRaster("silk-fascia",size:512),true)
      }
    }
    cityMaterials = materials
    asphaltNormal = try texture(1024, 1024, DistrictDecoration.quarterRaster("asphalt-normal", size: 1024), false)
    let b = appearance.frontage.baseColor
    let r = appearance.frontage.metallicRoughnessMap
    plaster = try texture(b.width, b.height, b.rgba, true)
    roughness = try texture(r.width, r.height, r.rgba, false)
    let sd = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .depth32Float, width: 1024, height: 1024, mipmapped: false)
    sd.usage = [.renderTarget, .shaderRead]
    sd.storageMode = .private
    guard let sm = dev.makeTexture(descriptor: sd) else { throw QuarterDrawError.allocation }
    shadow = sm
    if KavyaBungalow.isLayout(layout), var home = try KavyaHomePlayer.loadIfAvailable(from: homePackDirectory) {
      guard let indexBuffer = dev.makeBuffer(bytes: home.indices,
        length: home.indices.count * MemoryLayout<UInt16>.stride) else { throw QuarterDrawError.allocation }
      let vertices = home.staticVertices()
      guard let vertexBuffer = dev.makeBuffer(bytes: vertices,
        length: vertices.count * MemoryLayout<QuarterVertex>.stride) else { throw QuarterDrawError.allocation }
      for name in home.clipNames {
        guard let buffer = home.withClipBytes(name, { bytes in
          dev.makeBuffer(bytes: bytes.baseAddress!, length: bytes.count)
        }) ?? nil else { throw QuarterDrawError.allocation }
        homeClips[name] = buffer
      }
      if home.hasSkinTextures {
        for index in 0..<4 {
          guard let map = home.skinMap(index) else { throw QuarterDrawError.resource }
          homeSkinTextures.append(try texture(1024,1024,map,false))
        }
      }
      home.discardUploadData()
      homePlayer = home
      homeIndices = indexBuffer
      homeVertices = vertexBuffer
    }
    let localWardrobe = homePlayer == nil && PhotoCastPreview.isEnabled(in: layout) && DistrictDecoration.localKavyaPack != nil
    let detailName = "kavya-photo-skin-detail"
    if localWardrobe, let directory = DistrictDecoration.localKavyaPack,
       FileManager.default.fileExists(atPath: directory.appendingPathComponent(detailName + ".rgba").path) {
      skinDetail = try texture(256, 256, DistrictDecoration.quarterRaster(detailName, size: 256), false)
    } else {
      skinDetail = nil
    }
    typealias SurfaceMaps = [UInt16:(any MTLTexture, any MTLTexture, any MTLTexture)]
    var cachedPhotoMaps = [String:SurfaceMaps]()
    func vertexBuffer(_ vertices: [SceneMesh.Vertex], plan: TriangleRefinement? = nil,
                      roots: [Int:Float] = [:], trim: [V3:Float] = [:],
                      response: [Int:V3] = [:], elbows: [Int:V3] = [:],
                      undercoat: [Int:Float] = [:]) throws -> any MTLBuffer {
      var packed = vertices.map { QuarterVertex($0.position, $0.normal, $0.uv, [1, 1, 1]) }
      for (i,travel) in response { packed[i].tint = V4(travel,-1) }
      for (index,root) in roots { packed[index].uv.z = 1+root }
      for (index,density) in undercoat { packed[index].uv.w = density }
      for (index,radius) in elbows { packed[index].tint = V4(radius,-2) }
      if !trim.isEmpty {
        for (i,v) in vertices.enumerated() {
          if let arc = trim[v.position] { packed[i].uv.w = max(0,0.040-arc) }
        }
      }
      if let plan {
        // Derived slots contain only references into the immutable source stream.
        packed += plan.edges.map { edge in
          QuarterVertex([Float(edge.first), Float(edge.second), edge.smooth ? 1 : 0], .zero, .zero, .zero)
        }
      }
      guard let buffer = dev.makeBuffer(bytes: packed, length: packed.count * MemoryLayout<QuarterVertex>.stride)
      else { throw QuarterDrawError.allocation }
      return buffer
    }
    func draws(_ mesh: SceneMesh, detail: Float = 0, counterMaps: (any MTLTexture, any MTLTexture)? = nil, car: Bool = false, clothing: Bool = false, kavya: Bool = false,
               photo: String? = nil, shared: (vertices: any MTLBuffer, first: UInt16)? = nil) throws -> [PlayDraw] {
      // The pose and skin streams index the complete actor. Rebase each validated chunk once at upload.
      let plan = detail > 0 && shared == nil
        ? TriangleRefinement(vertexCount: mesh.vertices.count, indices: mesh.indices) : nil
      let vb = try shared?.vertices ?? vertexBuffer(mesh.vertices, plan:plan)
      let indices = plan?.indices ?? shared.map { chunk in mesh.indices.map { $0 + chunk.first } } ?? mesh.indices
      let factor = plan == nil ? 1 : 4
      guard let ib = dev.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt16>.stride)
      else { throw QuarterDrawError.allocation }
      let materials = try Dictionary(
        uniqueKeysWithValues: mesh.materials.map { m in
          (m.handle, (m, try m.baseColor.map { try texture($0.width, $0.height, $0.rgba, true) }))
        })
      var photoMaps = photo.flatMap { cachedPhotoMaps[$0] } ?? [:]
      if let photo, photoMaps.isEmpty {
        for (id, region): (UInt16,String) in [(0,"body"),(1,"head")] {
          let prefix = photo+"-"+region+"-"
          let size = photo == "kavya-photo" && localWardrobe ? 1024 : 512
          photoMaps[id] = try (texture(size,size,DistrictDecoration.quarterRaster(prefix+"base", size:size),true),
                               texture(size,size,DistrictDecoration.quarterRaster(prefix+"normal", size:size),false),
                               texture(size,size,DistrictDecoration.quarterRaster(prefix+"roughness", size:size),false))
        }
        if photo == "kavya-photo", localWardrobe {
          for id: UInt16 in 2...5 { photoMaps[id] = photoMaps[0] }
        }
        cachedPhotoMaps[photo] = photoMaps
      }
      return mesh.submeshes.map { sub in
        let (m, tex) = materials[sub.material]!
        let tint = m.linearColor
        let f = m.metallicRoughness
        // The authored car uses slot zero for clear-coated paint and slot two for laminated glass.
        let alpha: Float = car && sub.material.rawValue == 2 ? 0.52 : 1
        var finish: Float = clothing && tex != nil ? 13 : car && sub.material.rawValue == 0 ? 10 : 0
        if kavya {
          // Slots in the authored Kavya pack: clothed body, sclera and iris.
          switch sub.material.rawValue {
          case 0: finish = 23
          case 2: finish = 36 // Opaque groom, flow along U.
          case 3: finish = 37 // Raised locks and plait, flow along V.
          case 4, 5: finish = 24
          default: break
          }
        }
        if photo != nil {
          switch sub.material.rawValue {
          case 0,1: finish = 40
          case 2: finish = 38
          case 3,4,5: finish = 39
          default: break
          }
          if photo == "kavya-photo", localWardrobe {
            if sub.material.rawValue == 0 { finish = 46 } // Local body atlas, including eyes and teeth.
            if sub.material.rawValue == 1 { finish = 47 } // Local face atlas.
            if sub.material.rawValue == 2 { finish = 44 }
            if (3...5).contains(sub.material.rawValue) { finish = 45 }
          }
        }
        if car && sub.material.rawValue == 3 { finish = 22 }
        if car && sub.material.rawValue == 4 { finish = 14 }
        if car && sub.material.rawValue == 9 { finish = 15 }
        // Only the stone slab in the authored counter uses this pair.
        if let maps = counterMaps, sub.material.rawValue == 0 {
          return PlayDraw(
            vertices: vb, indices: ib, offset: sub.indexRange.lowerBound * 2,
            count: sub.indexRange.count, color: [0.58,0.56,0.48],
            surface: [0.4,0,87,1], texture: maps.0,
            detailNormal: maps.1, detailRoughness: maps.1)
        }
        let refinement = plan == nil ? V4.zero : V4(Float(mesh.vertices.count),detail,Float(sub.material.rawValue),0)
        return PlayDraw(
          refinement: refinement, vertices: vb, indices: ib, offset: sub.indexRange.lowerBound * 2 * factor,
          count: sub.indexRange.count * factor, color: tint,
          surface: [f?.roughness ?? 0.78, f?.metallic ?? 0, finish, alpha],
          texture: photoMaps[sub.material.rawValue]?.0 ?? tex,
          detailNormal: photoMaps[sub.material.rawValue]?.1,detailRoughness:photoMaps[sub.material.rawValue]?.2)
      }
    }
    let calibration = ProcessInfo.processInfo.environment
    // Deliberate legacy calibration requests must keep their old topology,
    // including private packs and explicit photo/phone/performer probes.
    let legacyCalibration = calibration["MONSOON_PHOTO_CAST_QA"] == "1"
      || calibration["MONSOON_PHONE_QA"] == "1" || calibration["MR_PERFORMER_STUDY"] == "1"
      || calibration["MONSOON_PHOTO_CAST"] != nil || DistrictDecoration.localKavyaPack != nil
    // A clean checkout without the optional cooked private assets still runs
    // the previously shipped cast. If a manifest is present but invalid, load
    // throws rather than silently accepting a broken or partially copied pack.
    if layout.footprint == RegionalAtlas.bounds && RegionalSkinnedCast.enabled && !legacyCalibration,
       let cast = try RegionalSkinnedCast.load() {
      // New rig UVs use the shipped surface maps, not the optional private
      // wardrobe's different-resolution atlas. Share maps across actors.
      typealias MapSet = (any MTLTexture, any MTLTexture, any MTLTexture)
      func maps(_ prefix: String,size:Int=512) throws -> MapSet {
        try (texture(size,size,DistrictDecoration.bundledQuarterRaster(prefix+"base",size:size),true),
             texture(size,size,DistrictDecoration.bundledQuarterRaster(prefix+"normal",size:size),false),
             texture(size,size,DistrictDecoration.bundledQuarterRaster(prefix+"roughness",size:size),false))
      }
      func improvedMaps(_ skin:String,region:String) throws -> MapSet {
        let prefix="regional-"+(skin=="kavya-photo" ? "kavya" : "idris")+"-skin-"+region+"-"
        let available=["base","normal","roughness"].map {
          (try? DistrictDecoration.quarterResource(prefix+$0,extension:"rgba")) != nil
        }
        if available.contains(true) {
          guard available.allSatisfy({$0}) else {throw QuarterDrawError.resource}
          return try maps(prefix,size:1024)
        }
        return try maps(skin+"-"+region+"-")
      }
      let irisMap: (any MTLTexture)?
      if let _=try? DistrictDecoration.quarterResource("regional-eye-iris",extension:"rgba") {
        irisMap=try texture(128,128,DistrictDecoration.bundledQuarterRaster("regional-eye-iris",size:128),true)
      } else {irisMap=nil}
      var skins = [String:SurfaceMaps]()
      let fabric = try maps("regional-wardrobe-fabric-")
      // Use AEGIS's validated garment parameters in the existing scene pass.
      guard let weave = PortraitRig.WovenFabric(threadSpacingMetres:0.0012,
        relief:0.6, sheen:0.72, wetDarkening:0.43) else { throw QuarterDrawError.invalidPose }
      let textile = V4(weave.threadSpacingMetres,weave.relief,weave.sheen,weave.wetDarkening)
      let shoe = try maps("regional-wardrobe-shoe-")
      guard MemoryLayout<KavyaSkeletalPlayer.Influence>.stride == 32 else { throw QuarterDrawError.invalidPose }
      // Fit the captured seated pelvis to the actual stool, using the low
      // posterior trouser vertices rather than an arbitrary root translation.
      // Unsupported geometry stays on the existing validated seated lane.
      func calibratedTeaSeat(_ actor: RegionalSkinnedCast.Actor) -> V3? {
        let rig = actor.motion.skeleton
        guard actor.motion.clips["seat"] != nil,
              let rest = rig.globalMatrices(for:rig.restPose),
              let pose = actor.motion.pose(input:.init(seat:1)),
              let seated = rig.globalMatrices(for:pose),
              let palette = rig.skinningMatrices(for:pose), rest.count == rig.joints.count, seated.count == rig.joints.count
        else { return nil }
        let bind = rest[1].columns.3, hip = seated[1].columns.3
        var contact = [V3]()
        for part in actor.parts {
          let binding = part.binding, mesh = binding.mesh
          for sub in mesh.submeshes where sub.material.rawValue == 4 {
            for index in Set(mesh.indices[sub.indexRange]) {
              let i = Int(index), p = mesh.vertices[i].position
              guard abs(p.x-bind.x) < 0.23, p.y >= bind.y-0.22,
                    p.y <= bind.y+0.10, p.z <= bind.z+0.02 else { continue }
              let influence = binding.influences[i]
              var q = V4.zero
              for lane in 0..<4 {
                let joint = Int(influence.jointIndices[lane])
                guard palette.indices.contains(joint) else { return nil }
                q += palette[joint] * V4(p,1) * influence.weights[lane]
              }
              if q.x.isFinite && q.y.isFinite && q.z.isFinite,
                 abs(q.x-hip.x) < 0.25, q.y < hip.y+0.03, q.z <= hip.z+0.04 {
                contact.append([q.x,q.y,q.z])
              }
            }
          }
        }
        guard contact.count >= 8, let low = contact.map(\.y).min() else { return nil }
        let base = contact.filter { $0.y <= low+0.025 }
        guard !base.isEmpty else { return nil }
        let center = base.reduce(Float.zero) { $0+$1.z } / Float(base.count)
        // Standing Dev faces the aisle (local +Z toward -X), and the stool
        // center is 43.75 cm behind his floor-space controller anchor.
        let offset = V3(0,TeaResident.seatHeight+0.008-low,-0.4375-center)
        guard abs(offset.y) <= 0.22, (-0.65...0.10).contains(offset.z) else { return nil }
        return offset
      }
      var rigVertexCount = 0
      // Sorting is for repeatable admission and diagnostics, not draw order.
      for name in cast.actors.keys.sorted() {
        guard let actor = cast.actors[name], let first = actor.parts.first else {
          throw QuarterDrawError.invalidPose
        }
        let joints = first.binding.skeleton.joints.count
        let sourceEyes = joints == 52 && irisMap != nil ? Self.fittedEyes(actor) : []
        let fit = PortraitFit(eyes:sourceEyes,skin:actor.skin,hero:name == "kavya" && RegionalSkinnedCast.highFidelityHero)
        let eyes = sourceEyes.map { FittedEye(pivot:$0.pivot + (fit?.shift ?? .zero), axis:$0.axis) }
        // 54 * 64 = 3,456 bytes stays within Metal's 4 KiB inline
        // vertex data limit. Accept the prior body-only cast as a fallback.
        guard RegionalSkinnedCast.supportedJointCount(joints),
              (joints + eyes.count) * MemoryLayout<simd_float4x4>.stride <= 4096
        else { throw QuarterDrawError.invalidPose }
        if skins[actor.skin] == nil {
          skins[actor.skin] = try [0: improvedMaps(actor.skin,region:"body"), 1: improvedMaps(actor.skin,region:"head")]
        }
        guard var skinMaps = skins[actor.skin] else { throw QuarterDrawError.resource }
        if name == "kavya", RegionalSkinnedCast.highFidelityHero {
          // A separate bounded hero head texture preserves the shared donor
          // maps and leaves the other eleven characters unchanged.
          guard let head = skinMaps[1], let source = MipmappedRGBA8Source(
            edge: 2048, maximumMipBytes: 24 * 1024 * 1024) else { throw QuarterDrawError.resource }
          let bytes = try source.readBase(from: DistrictDecoration.quarterResource(
            "regional-kavya-hero-head-base", extension: "rgba"))
          let base = try quarterTexture(source.edge, source.edge, bytes, true,
            device: dev, queue: queue, external: source)
          skinMaps[1] = (base,head.1,head.2)
        }
        let originals = actor.parts.map { $0.binding }
        let dressed = fit?.fittedLids == true
          ? CompactGarment.dressed(originals,highSockets:fit?.highSockets == true) : nil
        let tailored = dressed.flatMap { actor.motion.lead?.refit($0.bindings) }
        let bindings = tailored ?? dressed?.bindings ?? CompactGarment.fitted(originals,compact:fit?.compact == true) ?? originals
        let brows = fit?.fittedLids == true
          ? CompactPortrait.brows(bindings,highSockets:fit?.highSockets == true) : [:]
        let groom = fit?.fittedLids == true ? CompactGroom(bindings) : nil
        let profiles = fit?.fittedLids == true
          ? CompactPortrait.profiles(bindings,highSockets:fit?.highSockets == true) : [:]
        var bindRadius: Float = 0
        let parts = try bindings.map { binding -> RegionalRigPart in
          let mesh = binding.mesh
          guard binding.skeleton.joints.count == joints, binding.influences.count == mesh.vertices.count
          else { throw QuarterDrawError.invalidPose }
          var influences = binding.influences.map {
            KavyaSkeletalPlayer.Influence(joints: $0.jointIndices, weights: $0.weights)
          }
          var fitted = mesh.vertices
          var roots = [Int:Float]()
          var undercoat = [Int:Float]()
          var elbows = [Int:V3]()
          if let lead = actor.motion.lead, tailored != nil {
            for sub in mesh.submeshes where sub.material.rawValue == 0 || sub.material.rawValue == 3 {
              for index in Set(mesh.indices[sub.indexRange]) {
                let i = Int(index)
                if let radius = lead.elbowRadius(fitted[i].position,influence:binding.influences[i]) {
                  elbows[i] = radius
                }
              }
            }
          }
          if !eyes.isEmpty {
            if let fit, fit.fittedLids {
              if let groom {
                for sub in mesh.submeshes where sub.material.rawValue == 2 {
                  for raw in mesh.indices[sub.indexRange] {
                    let i = Int(raw)
                    guard let lock = groom.samples[mesh.vertices[i].position] else { continue }
                    fitted[i] = lock.vertex
                    roots[i] = lock.root
                    influences[i] = .init(joints:[4,5,0,0],weights:[1-lock.head,lock.head,0,0])
                  }
                }
              }
              for sub in mesh.submeshes where sub.material.rawValue == 8 {
                for raw in mesh.indices[sub.indexRange] {
                  let i = Int(raw)
                  guard let brow = brows[mesh.vertices[i].position] else { continue }
                  fitted[i] = brow.vertex
                  influences[i] = .init(joints:[4,5,0,0],weights:[1-brow.head,brow.head,0,0])
                }
              }
              for sub in mesh.submeshes where sub.material.rawValue == 1 {
                for index in mesh.indices[sub.indexRange] {
                  let v = mesh.vertices[Int(index)]
                  let skin = profiles[v.position]?.apply(to:v) ?? (fit.compact ? CompactPortrait.contour(v) : v)
                  let i = Int(index)
                  let jaw = CompactPortrait.jaw(v.position,binding.influences[i],highSockets:fit.highSockets)
                  influences[i] = .init(joints:jaw.jointIndices,weights:jaw.weights)
                  fitted[i] = fit.lid(skin)
                  if let density = groom?.undercoat[v.position] { undercoat[i] = density }
                }
              }
            }
            for sub in mesh.submeshes where [6,7].contains(sub.material.rawValue) {
              for index in mesh.indices[sub.indexRange] {
                let i = Int(index)
                let iris = sub.material.rawValue == 7
                if let fit {
                  guard let vertex = fit.vertex(mesh.vertices[i],iris:iris) else { throw QuarterDrawError.invalidPose }
                  fitted[i] = vertex
                }
                // AEGIS raises the cornea above the globe. Rotate it with
                // the pigment so it cannot occlude an inward glance.
                guard iris || fit != nil else { continue }
                let joint = joints + (mesh.vertices[i].position.x < 0 ? 0 : 1)
                influences[i] = .init(joints: [UInt16(joint),0,0,0], weights: [1,0,0,0])
              }
            }
          }
          guard let influenceBuffer = dev.makeBuffer(bytes: influences,
                  length: influences.count * MemoryLayout<KavyaSkeletalPlayer.Influence>.stride),
                let indexBuffer = dev.makeBuffer(bytes: mesh.indices,
                  length: mesh.indices.count * MemoryLayout<UInt16>.stride)
          else { throw QuarterDrawError.allocation }
          let trim = mesh.submeshes.contains { $0.material.rawValue == 3 } ? dressed?.trim : nil
          var response = [Int:V3]()
          if let fit, fit.fittedLids && (name == "kavya" || name == "idris") {
            for sub in mesh.submeshes where sub.material.rawValue == 1 {
              for raw in Set(mesh.indices[sub.indexRange]) {
                let i = Int(raw)
                response[i] = CompactPortrait.response(fitted[i],anatomy:fit.anatomy)
              }
            }
          }
          for (i,v) in fitted.enumerated() {
            let extent = simd_length(v.position) + simd_length(response[i] ?? .zero)
            // Allow for the 8 mm shirt response and bent elbow correction.
            bindRadius = max(bindRadius,extent + (elbows[i] == nil ? 0.01 : 0.017))
          }
          let vertices = try vertexBuffer(fitted,roots:roots,trim:trim ?? [:],response:response,
                                          elbows:elbows,undercoat:undercoat)
          let materials = Dictionary(uniqueKeysWithValues: mesh.materials.map { ($0.handle,$0) })
          rigVertexCount += mesh.vertices.count
          let surfaces = try mesh.submeshes.map { sub -> PlayDraw in
            guard let m = materials[sub.material] else { throw QuarterDrawError.invalidPose }
            let slot = sub.material.rawValue
            let finish: Float
            let materialMaps: MapSet?
            var woven = V4.zero
            switch slot {
            case 0,1: finish = 40; materialMaps = skinMaps[slot]
            case 2: finish = 38; materialMaps = nil
            case 3,4,9: finish = 45; materialMaps = fabric; woven = textile
            case 5: finish = 45; materialMaps = shoe
            case 7 where actor.motion.skeleton.joints.count==52 && irisMap != nil:
              finish = 83; materialMaps = nil
            default: finish = 0; materialMaps = nil
            }
            let native = try m.baseColor.map { try texture($0.width,$0.height,$0.rgba,true) }
            let face = fit?.fittedLids == true && (slot == 1 || slot == 2 || (slot == 8 && !brows.isEmpty))
            return PlayDraw(refinement:V4(0,face ? 13 : 0,Float(slot),face && fit?.highSockets == true ? 2 : 0),textile:woven,vertices:vertices,indices:indexBuffer,
              offset:sub.indexRange.lowerBound * MemoryLayout<UInt16>.stride,
              count:sub.indexRange.count,color:m.linearColor,
              surface:[m.metallicRoughness?.roughness ?? 0.78,
                       m.metallicRoughness?.metallic ?? 0,finish,1],
              texture:materialMaps?.0 ?? (finish==83 && slot==7 ? irisMap : native),detailNormal:materialMaps?.1,detailRoughness:materialMaps?.2)
          }
          return RegionalRigPart(draws:surfaces,influences:influenceBuffer)
        }
        var optics: RegionalRigPart?
        if let fit, fit.fittedLids, let irisMap {
          guard let lens = CompactEyes(fit) else { throw QuarterDrawError.invalidPose }
          let weights = Array(repeating:KavyaSkeletalPlayer.Influence(joints:[4,5,0,0],
            weights:[0.43,0.57,0,0]),count:lens.points.count)
          bindRadius = max(bindRadius,lens.bindRadius)
          guard let points = dev.makeBuffer(bytes:lens.points,
                  length:lens.points.count*MemoryLayout<QuarterVertex>.stride),
                let indices = dev.makeBuffer(bytes:lens.indices,
                  length:lens.indices.count*MemoryLayout<UInt16>.stride),
                let influenceBuffer = dev.makeBuffer(bytes:weights,
                  length:weights.count*MemoryLayout<KavyaSkeletalPlayer.Influence>.stride)
          else { throw QuarterDrawError.allocation }
          let surface = PlayDraw(refinement:[0,12,lens.closureHeight,fit.highSockets ? 2 : 0],vertices:points,indices:indices,
            count:lens.indices.count,color:[1,1,1],surface:[0.33,0,83,1],texture:irisMap)
          optics = RegionalRigPart(draws:[surface],influences:influenceBuffer)
          rigVertexCount += lens.points.count
        }
        let seatFit = name == "dev" ? calibratedTeaSeat(actor) : nil
        if name == "dev" { print("Regional tea seat contact · \(String(describing:seatFit))") }
        regionalRigDraws[name] = RegionalRigActor(bindRadius:bindRadius,eyes:eyes,fittedLids:fit?.fittedLids == true,optics:optics,
          blinkPhase:name == "kavya" ? 0 : Float(name.utf8.reduce(0) { $0+Int($1) }%103)*0.067,
          parts:parts,motion:actor.motion,jointCount:joints,seatOffset:seatFit)
      }
      print("Regional skeletal cast ready · \(regionalRigDraws.count) actors · \(rigVertexCount) vertices")
    }
    let preview = homePlayer == nil && PhotoCastPreview.isEnabled(in: layout)
    // The survey and the playable route share the same default cast and clothing.
    let detailedCast = TeaStudy.enabled && !preview && homePlayer == nil && !KavyaBungalow.isLayout(layout)
      && layout.footprint != RegionalAtlas.bounds
    let atlasSize = detailedCast ? 512 : 128
    let atlasName = detailedCast ? "kavya-portrait" : "kavya-complexion"
    complexion = try texture(atlasSize, atlasSize,
      DistrictDecoration.quarterRaster(atlasName, size: atlasSize), true)
    let playerName = preview ? "kavya-photo" : "kavya"
    let player = try DistrictDecoration.authoredMesh(playerName)
    let accessories = localWardrobe ? try ["face", "outfit", "shoes", "groom"].map {
      try DistrictDecoration.authoredMesh("kavya-photo-" + $0)
    } : []
    poseCount = player.vertices.count + accessories.reduce(0) { $0 + $1.vertices.count }
    let playerLimit = localWardrobe ? 16_384 : SceneMesh.vertexLimit
    guard poseCount <= playerLimit else { throw QuarterDrawError.invalidPose }
    if localWardrobe, let directory = KavyaSkeletalPlayer.directory {
      let rig = try KavyaSkeletalPlayer(directory: directory, meshes: [player] + accessories)
      let influences = rig.influences
      guard influences.count == poseCount,
            let buffer = dev.makeBuffer(bytes: influences,
              length: influences.count * MemoryLayout<KavyaSkeletalPlayer.Influence>.stride) else {
        throw QuarterDrawError.allocation
      }
      skeletalPlayer = rig
      skeletalInfluences = buffer
    }
    func readPoses(_ name: String, count: Int, clips: Int = 12) throws -> any MTLBuffer {
      let url = try DistrictDecoration.quarterResource(name, extension: "poses")
      guard let data = try readExactDistrictBytes(from: url, expected: 16 + count * clips * 12 * 12)
      else { throw QuarterDrawError.invalidPose }
      let header = data.prefix(16)
      guard header.prefix(4) == Data("KVP1".utf8),
        header.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }) == count,
        header.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self) }) == clips,
        header.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self) }) == 12,
        let buf = data.withUnsafeBytes({
          dev.makeBuffer(bytes: $0.baseAddress!.advanced(by: 16), length: data.count - 16)
        })
      else { throw QuarterDrawError.invalidPose }
      return buf
    }
    func greetingSkin(_ name: String, count: Int, maximumVertices: Int = SceneMesh.vertexLimit) throws -> any MTLBuffer {
      let url = try DistrictDecoration.quarterResource(name, extension:"greet")
      guard let data = try PhotoGreetingSkin.read(from:url,vertexCount:count,maximumVertices:maximumVertices),
            let buffer = data.withUnsafeBytes({
              dev.makeBuffer(bytes:$0.baseAddress!.advanced(by:8),length:data.count-8)
            }) else { throw QuarterDrawError.invalidPose }
      return buffer
    }
    photoKavyaGreeting = preview ? try greetingSkin(playerName,count:poseCount,maximumVertices:playerLimit) : nil
    if layout.footprint == RegionalAtlas.bounds, RegionalAtlas.CoastMarket.detailed,
       let path = ProcessInfo.processInfo.environment["MR_MARKET_PERFORMER"], path.hasPrefix("/") {
      do {
        let pack = try VertexAnimationPack(file:URL(fileURLWithPath:path))
        guard pack.clips == 2, pack.framesPerClip == 12 else { throw QuarterDrawError.invalidPose }
        performerPack = pack
        print("Market performer ready · \(pack.parts.count) parts")
      } catch {
        print("Market performer unavailable. Retaining the original cast.")
      }
    }
    let people = layout.footprint == RegionalAtlas.bounds ? RegionalResident.roster
      : KavyaBungalow.isLayout(layout) ? Array(RegionalResident.roster.prefix(3)) : []
    regionalPeople = try people.map { person in
      let name=person.name.lowercased(), mesh=try DistrictDecoration.authoredMesh(name)
      return WalkingMesh(parts:try draws(mesh),poses:try readPoses(name,count:mesh.vertices.count,clips:["idris","elena","mahesh"].contains(name) ? 6 : 2),count:mesh.vertices.count)
    }
    if KavyaBungalow.isLayout(layout) {
      for person in RegionalResident.roster.prefix(3) {
        let name=person.name.lowercased(), mesh=try DistrictDecoration.authoredMesh(name)
        let url=try DistrictDecoration.quarterResource(name,extension:"poses")
        guard let source=try readExactDistrictBytes(from:url,expected:16+mesh.vertices.count*6*12*12),
              let layer=BungalowNeighborOuterwear.build(mesh:mesh,source:source,clearance: bungalowNeighborOuterwear.isEmpty ? 35 : 20),
              let vertices=dev.makeBuffer(bytes:mesh.vertices.map { QuarterVertex($0.position,$0.normal,$0.uv,[1,1,1]) },
                                         length:mesh.vertices.count*MemoryLayout<QuarterVertex>.stride),
              let indices=dev.makeBuffer(bytes:layer.indices,length:layer.indices.count*MemoryLayout<UInt16>.stride),
              let poses=layer.poses.withUnsafeBytes({ dev.makeBuffer(bytes:$0.baseAddress!,length:$0.count) })
        else { throw QuarterDrawError.resource }
        let colors: [V3] = [[0.15,0.25,0.29],[0.38,0.25,0.16],[0.25,0.30,0.18]]
        let item=PlayDraw(vertices:vertices,indices:indices,count:layer.indices.count,color:colors[bungalowNeighborOuterwear.count],
                          surface:[0.66,0,0,1])
        bungalowNeighborOuterwear.append(WalkingMesh(parts:[item],poses:poses,count:mesh.vertices.count))
      }
    }
    bungalowNeighborGreeting = try (KavyaBungalow.isLayout(layout) ? Array(RegionalResident.roster.prefix(3)) : []).map { person in
      let name = person.name.lowercased()
      let mesh = try DistrictDecoration.authoredMesh(name)
      return try greetingSkin(name + ".npc", count:mesh.vertices.count)
    }
    if KavyaBungalow.isLayout(layout) {
      let name = "elena-green-dress"
      let mesh = try DistrictDecoration.authoredMesh(name)
      elenaGreenDress = try WalkingMesh(parts: draws(mesh),
        poses: readPoses(name, count: mesh.vertices.count, clips: 6), count: mesh.vertices.count)
      // The dress appends vertices to Elena's base mesh. Preserve the arm
      // weights for the original vertices and give the added cloth zero weight.
      let baseCount = try DistrictDecoration.authoredMesh("elena").vertices.count
      guard bungalowNeighborGreeting.count > 1, mesh.vertices.count >= baseCount else { throw QuarterDrawError.invalidPose }
      let original = bungalowNeighborGreeting[1]
      let length = original.length + (mesh.vertices.count - baseCount) * 2
      guard let padded = dev.makeBuffer(length:length, options:.storageModeShared) else { throw QuarterDrawError.resource }
      memset(padded.contents(), 0, length)
      memcpy(padded.contents(), original.contents(), original.length)
      elenaGreenDressGreeting = padded
    } else { elenaGreenDress = nil; elenaGreenDressGreeting = nil }
    if preview && layout.footprint == RegionalAtlas.bounds {
      let name = "idris-photo"
      let mesh = try DistrictDecoration.authoredMesh(name)
      photoIdris = try WalkingMesh(parts:draws(mesh,photo:name),
                                 poses:readPoses(name,count:mesh.vertices.count,clips:6),count:mesh.vertices.count)
      photoIdrisGreeting = try greetingSkin(name,count:mesh.vertices.count)
    } else {
      photoIdris = nil
      photoIdrisGreeting = nil
    }
    pedestrians = try (KavyaBungalow.isLayout(layout) ? [] : PavementWalker.initial).map { walker in
      try (walker.adult == .ritu ? [""] : ["", "-outfit"]).map { suffix in
        let name = walker.name + suffix
        let mesh = try DistrictDecoration.authoredMesh(name)
        return WalkingMesh(
          parts: try draws(mesh, clothing: !suffix.isEmpty),
          poses: try readPoses(name, count: mesh.vertices.count, clips: 2),
          count: mesh.vertices.count)
      }
    }
    roofCell = try KavyaBungalow.isLayout(layout) ? [] : draws(DistrictDecoration.authoredMesh("quarter-rooftop-cell"))
    poseBuffer = try readPoses(playerName, count: poseCount)
    if KavyaBungalow.isLayout(layout) {
      devCount = 0
      resident = []
      devPoses = poseBuffer
    } else {
      let shopkeeper = try DistrictDecoration.authoredMesh("dev")
      devCount = shopkeeper.vertices.count
      resident = try draws(shopkeeper, detail:detailedCast ? 3 : 0)
      devPoses = try readPoses("dev", count: devCount, clips: 4)
    }
    func readFootContact(_ name: String, vertices: Int, hasSamples: Bool, maximumVertices: Int = SceneMesh.vertexLimit) throws -> QuarterFootContact {
      let url = try DistrictDecoration.quarterResource(name, extension: "feet")
      guard let data = try QuarterFootContact.read(from: url, vertices: vertices, hasSamples: hasSamples, maximumVertices: maximumVertices)
      else { throw QuarterDrawError.invalidPose }
      return data
    }
    func legBuffer(_ weights: Data) throws -> any MTLBuffer {
      guard let buffer = weights.withUnsafeBytes({
        dev.makeBuffer(bytes: $0.baseAddress!, length: $0.count)
      }) else { throw QuarterDrawError.allocation }
      return buffer
    }
    let contactRig = try readFootContact(playerName, vertices: poseCount, hasSamples: true, maximumVertices: playerLimit)
    footContact = contactRig
    let lookURL = try DistrictDecoration.quarterResource(playerName, extension: "look")
    guard let lookData = try readExactDistrictBytes(from: lookURL, expected: QuarterLookRig.byteCount),
          let lookRig = QuarterLookRig(data: lookData) else { throw QuarterDrawError.invalidPose }
    self.lookRig = lookRig
    bodyLegWeights = try legBuffer(contactRig.weights)
    if preview || homePlayer != nil {
      outfitCount = 0
      outfitPoses = poseBuffer
      outfitLegWeights = bodyLegWeights
    } else {
      let clothes = try DistrictDecoration.authoredMesh("kavya-outfit")
      outfitCount = clothes.vertices.count
      outfitPoses = try readPoses("kavya-outfit",count:outfitCount)
      outfitLegWeights = try legBuffer(readFootContact("kavya-outfit",vertices:outfitCount,hasSamples:false).weights)
      outfit = try draws(clothes,detail:detailedCast ? 2 : 0,clothing:true)
    }
    if homePlayer != nil {
      avatar = []
    } else if localWardrobe {
      let chunks = [player] + accessories
      let buffer = try vertexBuffer(chunks.flatMap(\.vertices))
      var first: UInt16 = 0
      for chunk in chunks {
        avatar += try draws(chunk, photo: playerName, shared: (buffer, first))
        first += UInt16(chunk.vertices.count)
      }
      if let path = ProcessInfo.processInfo.environment["MR_PORTRAIT_PACK"], !path.isEmpty,
         TeaStudy.enabled, layout.footprint != RegionalAtlas.bounds, !KavyaBungalow.isLayout(layout) {
        do {
          let pack = try PortraitAttachment.load(URL(fileURLWithPath:path,isDirectory:true),
            body:player, face:accessories[0], first:player.vertices.count, device:dev, queue:queue)
          let source = chunks.flatMap(\.vertices)
          let detail = pack.parts.flatMap(\.vertices).map {
            SceneMesh.Vertex(position:$0.position*0.01 + V3(0,1.65,0), normal:$0.normal, uv:$0.uv)
          }
          let performance = !pack.controls.isEmpty
          let human = !pack.grip.isEmpty
          var anchors = pack.anchors
          if performance { anchors.y = human ? 10 : 9 }
          let dense = try vertexBuffer(source + detail)
          if performance {
            // This buffer is private to the pending attachment and not yet submitted.
            let vertices = dense.contents().bindMemory(to:QuarterVertex.self,capacity:source.count+detail.count)
            for (i,w) in pack.grip.enumerated() {
              vertices[i].tint = w.lowHalf
              vertices[i].uv.z = w[4]
            }
            var vertex = source.count, index = 0
            for part in pack.parts {
              if [1,6,7,8].contains(part.submeshes[0].material.rawValue) {
                for j in part.vertices.indices {
                  let w = pack.controls[index]
                  vertices[vertex+j].tint = w.lowHalf
                  vertices[vertex+j].uv.z = w[4]
                  vertices[vertex+j].uv.w = w[5]
                  index += 1
                }
              }
              vertex += part.vertices.count
            }
          }
          // The original body also contains the simplified eye and mouth inserts.
          // Keep the pose table intact and omit only those triangles at close range.
          guard player.submeshes.count == 1, let bodyDraw = avatar.first, bodyDraw.surface.z == 46,
                let faceDraw = avatar.first(where: { $0.surface.z == 47 }) else {
            throw QuarterDrawError.invalidPose
          }
          let kept = PortraitAttachment.bodyIndices(player)
          guard !kept.isEmpty, let filtered = dev.makeBuffer(bytes:kept,length:kept.count*2) else {
            throw QuarterDrawError.allocation
          }
          var near = [PlayDraw(refinement:[0,7,performance ? 1 : 0,human ? 1 : 0],vertices:human ? dense : buffer,indices:filtered,count:kept.count,
            color:bodyDraw.color,surface:bodyDraw.surface,texture:bodyDraw.texture,
            detailNormal:bodyDraw.detailNormal,detailRoughness:bodyDraw.detailRoughness)]
          for var item in avatar where item.surface.z == 45 {
            item.refinement = [0,8,performance ? 1 : 0,human ? 1 : 0]
            near.append(item)
          }
          var offset = source.count
          for part in pack.parts {
            guard offset + part.vertices.count <= 65536 else { throw QuarterDrawError.invalidPose }
            let indices = part.indices.map { UInt16(Int($0)+offset) }
            guard let ib = dev.makeBuffer(bytes:indices,length:indices.count*2) else {
              throw QuarterDrawError.allocation
            }
            let slot = part.submeshes[0].material.rawValue
            let finish: Float = slot == 1 ? 47 : slot == 6 ? 88 : slot == 3 ? 89 : slot == 8 ? 90 : 44
            near.append(PlayDraw(refinement:anchors,vertices:dense,indices:ib,count:indices.count,
              color:[1,1,1],surface:[0.52,0,finish,1],texture:pack.textures[slot],
              detailNormal:faceDraw.detailNormal,detailRoughness:pack.textures[9] ?? faceDraw.detailRoughness))
            offset += part.vertices.count
          }
          nearActor = near
          print("Portrait ready",pack.parts.count,"chunks",offset-source.count,"vertices")
        } catch {
          print("Portrait unavailable. Retaining wardrobe.",type(of:error))
        }
      }
    } else {
      avatar = try draws(player,detail:detailedCast ? 1 : 0,kavya:!preview,photo:preview ? playerName : nil)
    }
    if KavyaBungalow.isLayout(layout) {
      apron = WalkingMesh(parts: [], poses: poseBuffer, count: 0)
    } else {
      let apronMesh = try DistrictDecoration.authoredMesh("dev-apron")
      apron = try WalkingMesh(parts: draws(apronMesh, detail:detailedCast ? 4 : 0, clothing: true),
                              poses: readPoses("dev-apron", count: apronMesh.vertices.count, clips: 4),
                              count: apronMesh.vertices.count)
    }
    if KavyaBungalow.isLayout(layout) {
      body = []; steeringWheel = []; door = []; wheels = []
    } else {
      body = try draws(DistrictDecoration.authoredMesh("quarter-hatch"), car: true)
      if DistrictStudy.enabled || (layout.footprint == RegionalAtlas.bounds && !DenseCoast.enabled) {
        body += try draws(QuarterHatchDetail.mesh(), car:true)
      }
      steeringWheel = try draws(DistrictDecoration.authoredMesh("quarter-steering"), car: true)
      door = try draws(DistrictDecoration.authoredMesh("quarter-door"), car: true)
      wheels = try draws(DistrictDecoration.authoredMesh("quarter-wheel"))
    }
    if layout.footprint == RegionalAtlas.bounds {
      parkedVehicles = try ParkedVehicle.allCases.map { vehicle in
        let catalog = try vehicle.load()
        let meshes = try vehicle.meshes(catalog)
        let point = catalog.parkedXZ
        let model = translate([point.x, RegionalAtlas.surface(point), point.y]) * rotate(catalog.yaw, [0,1,0])
        let cell = (point - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
        let wheelModels = catalog.wheels.map { center in
          model * translate(center) * rotate(center.x < 0 ? .pi : 0, [0, 1, 0])
        }
        return try ParkedVehicleDraws(
          bounds:Self.parkedBounds(body:meshes.body,model:model,wheel:meshes.wheel,wheels:wheelModels),
          body: draws(meshes.body), wheel: draws(meshes.wheel), transform: model,
          wheelTransforms: wheelModels,
          sector: RegionalAtlas.Sector(Int(floor(cell.x)), Int(floor(cell.y))))
      }
    }
    if !KavyaBungalow.isLayout(layout) {
      district = try draws(art)
      let stone = TeaStudy.enabled ? cityMaterials[.sangamTerrazzo] : nil
      let slabNormal = sangamTerrazzoNormal
      district += try draws(DistrictDecoration.authoredMesh("tea-counter"),
                            counterMaps: stone.map { ($0, slabNormal) })
      district += try draws(DistrictDecoration.authoredMesh("tea-urn"))
    }
    var kit = try bungalowKit ?? QuarterStreetscape(
      layout.footprint == RegionalAtlas.bounds ? DistrictLayout.loadQuarter() : layout)
    if DistrictStudy.enabled { kit.districtDrainage() }
    if LivingStudy.enabled { kit.districtCanopy(); kit.districtInterior() }
    if Self.regionalLook(layout), !RegionalAtlas.rebuilt, dev.hasUnifiedMemory,
       ProcessInfo.processInfo.environment["MR_CITY_SKY"] != "0" {
      citySky = CitySky(kit)?.bake(device:dev,queue:queue,library:library)
    }
    reflectedFacades = kit.reflectedFacades
    // Streamed upper-storey rooms are absent from the initial backdrop kit.
    apartmentRooms = try ApartmentRoomMaps.load(queue: queue,
        needed: kit.batches[.apartmentWindow] != nil || (useMarket && RegionalAtlas.landscape)
          || (layout.footprint == RegionalAtlas.bounds && !RegionalAtlas.rebuilt))
    let city = layout.footprint == RegionalAtlas.bounds && !DenseCoast.enabled
    district += try upload(kit,city:city)
    if KavyaBungalow.isLayout(layout) {
      for (name,finish,limit) in [("bungalow-tree-leaves",QuarterStreetscape.Finish.treeLeaves,120_000),
                                  ("bungalow-tree-trunk",.treeTrunk,90_000)] {
        let url = try DistrictDecoration.quarterResource(name,extension:"bin")
        let (data,count) = try BungalowTreeAsset.read(url,limit:limit)
        guard let buffer = data.withUnsafeBytes({ dev.makeBuffer(bytes:$0.baseAddress!.advanced(by:12),length:data.count-12) })
        else { throw QuarterDrawError.resource }
        bungalowTree.append(PlayDraw(vertices:buffer,count:count,color:[1,1,1],
          surface:[0.8,0,Float(finish.rawValue),1],texture:materials[finish]))
      }
      bungalowTreeInstances = QuarterStreetscape.bungalowTrees.map { tree in
        let size=tree.height/4.532637
        let model=translate(tree.base) * rotate(tree.rotation,[0,1,0]) * simd_float4x4(diagonal:[size,size,size,1])
        return (model:model,center:tree.base + V3(0,tree.height*0.5,0),radius:size*3.8)
      }
    }
    if preview {
      let url = try DistrictDecoration.quarterResource(playerName,extension:"phone")
      guard let data = try PhotoPhoneSkin.read(from:url,vertexCount:poseCount,maximumVertices:playerLimit) else {
        throw QuarterDrawError.invalidPose
      }
      let kit = PhoneProp.mesh()
      let count = kit.batches.values.map(\.count).max() ?? 0
      guard count > 0 else { throw QuarterDrawError.resource }
      var rigid = Data(data[8..<56])
      for _ in 0..<count { rigid.append(contentsOf:[255,255,0]) }
      guard let actor = data.withUnsafeBytes({
        dev.makeBuffer(bytes:$0.baseAddress!.advanced(by:8),length:data.count-8)
      }), let prop = rigid.withUnsafeBytes({
        dev.makeBuffer(bytes:$0.baseAddress!,length:rigid.count)
      }) else { throw QuarterDrawError.allocation }
      photoKavyaPhone = actor
      phonePropSkin = prop
      phoneProp = try upload(kit)
    }
    physicsCrate = try upload(QuarterPhysicsCrate.mesh())
    if KavyaBungalow.isLayout(layout) {
      bungalowDoorLeaf = try upload(BungalowDoors.mesh())
      for prop in BungalowTeaVisual.allCases { bungalowTeaProps[prop] = try upload(prop.mesh()) }
      for fitting in BungalowFitting.allCases { bungalowFittings[fitting] = try upload(fitting.mesh()) }
      hygienePuddle = try upload(BungalowHygieneVisuals.puddleMesh())
      for prop in BungalowSoloProp.allCases { bungalowSoloProps[prop] = try upload(prop.mesh()) }
      for prop in BungalowCoupleVisual.allCases { bungalowCoupleProps[prop] = try upload(prop.mesh()) }
      let centre = BungalowPhotography.frameCentre
      var frame = QuarterStreetscape()
      frame.box(centre, [0.46, 0.276, 0.035], .wood, [0.25, 0.12, 0.058])
      bungalowPhotoBacking = try upload(frame)
      let xy: [(Float, Float, Float, Float)] = [
        (-0.206,-0.116,0,1),(0.206,-0.116,1,1),(0.206,0.116,1,0),
        (-0.206,-0.116,0,1),(0.206,0.116,1,0),(-0.206,0.116,0,0)]
      let panel = xy.map { x, y, u, v in QuarterVertex(centre + [x,y,0.021],[0,0,1],[u,v],[1,1,1]) }
      bungalowPhotoPlane = dev.makeBuffer(bytes: panel, length: panel.count * MemoryLayout<QuarterVertex>.stride)
      guard bungalowPhotoPlane != nil else { throw QuarterDrawError.allocation }
    }
    if layout.footprint.contains(PatilWindow.center) { patilBlind = try upload(PatilWindow.blindMesh) }
    if layout.footprint == RegionalAtlas.bounds {
      if RegionalAtlas.rebuilt {
        ridgeDraws = try uploadClipped(.regionalBackdrop())
      } else {
        ridgeDraws = try uploadClipped(Self.continuousTerrain
          ? .regionalBackdrop(terrainOnly:true) : .regionalHorizon())
      }
      if RegionalAtlas.landscape { ridgeDraws += try uploadClipped(.landscapeRim()) }
      landmarkCasters = ridgeDraws.filter { $0.surface.z != Float(QuarterStreetscape.Finish.distantLand.rawValue) }
    }
  }

  /// Capture the game render with no desktop content or HUD included.
  func takeBungalowPhoto(_ session: QuarterSession, subject: BungalowPhotography.Subject) throws -> Data {
    guard let point = BungalowPhotography.view(for: subject, in: session) else { throw QuarterDrawError.resource }
    let width = BungalowPhotography.width, height = BungalowPhotography.height
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
      width: width, height: height, mipmapped: false)
    descriptor.storageMode = .shared
    descriptor.usage = .renderTarget
    guard let target = device.makeTexture(descriptor: descriptor), let command = queue.makeCommandBuffer()
    else { throw QuarterDrawError.allocation }
    var posed = session
    if case .portrait(let guest) = subject {
      posed.bungalowNeighbors.facePortraitCamera(guest, at: [point.eye.x, point.eye.z])
    }
    try encode(posed, into: target, command: command, observation: point, hidePlayer: subject == .garden)
    command.commit()
    command.waitUntilCompleted()
    guard command.status == .completed else { throw QuarterDrawError.command }
    var data = Data(count: BungalowPhotography.bytes)
    data.withUnsafeMutableBytes {
      target.getBytes($0.baseAddress!, bytesPerRow: width * 4,
        from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    }
    return data
  }

  func displayBungalowPhoto(_ data: Data) throws {
    guard data.count == BungalowPhotography.bytes else { throw QuarterDrawError.resource }
    let width = BungalowPhotography.width, height = BungalowPhotography.height
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb,
      width: width, height: height, mipmapped: false)
    descriptor.storageMode = .shared
    descriptor.usage = .shaderRead
    guard let texture = device.makeTexture(descriptor: descriptor) else { throw QuarterDrawError.allocation }
    data.withUnsafeBytes {
      texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                      withBytes: $0.baseAddress!, bytesPerRow: width * 4)
    }
    bungalowPhotoTexture = texture
  }

  private static let continuousTerrain = !RegionalAtlas.rebuilt
    && ProcessInfo.processInfo.environment["MR_CONTINUOUS_TERRAIN"] != "0"
  private static let lateHorizon = RegionalAtlas.landscape
    && ProcessInfo.processInfo.environment["MR_OCCLUDE_HORIZON"] == "1"
  private static let cityVisibilityEnabled = ProcessInfo.processInfo.environment["MR_CITY_VISIBILITY"] != "0"
  private static func cityVisibility(_ layout: StreetLayout) -> Bool {
    cityVisibilityEnabled && cullRegion && layout.footprint == RegionalAtlas.bounds && !DenseCoast.enabled
  }
  private static let planeRegion = RegionalAtlas.landscape
    && ProcessInfo.processInfo.environment["MR_REGION_CULLING"] == "planes"
  private static let clipParked = continuousTerrain && ProcessInfo.processInfo.environment["MR_PARKED_CULLING"] != "0"
  private static let clipRigDraws = !RegionalAtlas.landscape
    && ProcessInfo.processInfo.environment["MR_RIG_CULLING"] != "0"
  private static let traceCity = ProcessInfo.processInfo.environment["MR_VISIBILITY_COUNTS"] == "1"
  private(set) var cityPasses = Array(repeating:CityDrawPlan.Report(),count:CityDrawPlan.Pass.allCases.count)
  private(set) var clipRejected = 0
  private(set) var clipVertices = 0
  private(set) var clipTested = 0
  private static let lodRegion = RegionalAtlas.landscape
    && ProcessInfo.processInfo.environment["MR_REGION_CULLING"] == "lod"
  private static let gpuRegion = lodRegion || RegionalAtlas.landscape
    && ProcessInfo.processInfo.environment["MR_REGION_CULLING"] == "gpu"
  private static let cullRegion = planeRegion || gpuRegion || RegionalAtlas.landscape
    && ProcessInfo.processInfo.environment["MR_REGION_CULLING"] == "1"
    || !RegionalAtlas.landscape && ProcessInfo.processInfo.environment["MR_REGION_CULLING"] != "0"

  // Only static world-space sector batches. Use the actual vertex extent since
  // road joins and buildings can extend beyond their owning sector.
  private func sectorBounds(_ vertices: some Sequence<QuarterVertex>, _ finish: QuarterStreetscape.Finish) -> StaticClipBounds? {
    switch finish {
    case .tea, .stream, .tapLever: return nil
    case .districtLeaf where RegionalAtlas.landscape: return nil
    default: break
    }
    var low = V3(repeating: .infinity), high = -low
    for vertex in vertices {
      let point = V3(vertex.p.x, vertex.p.y, vertex.p.z)
      guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return nil }
      low = simd_min(low, point)
      high = simd_max(high, point)
    }
    // The ordinary foliage warp is at most a few centimetres; include
    // generous padding for the full study wind and cancellation margins.
    let pad = finish == .districtLeaf || finish == .coastalBough ? V3(repeating: 0.3) : .zero
    return StaticClipBounds(minimum:low-pad, maximum:high+pad)
  }

  // Keep triangle order, preserve each finish, and test each consecutive
  // group with the actual pass matrix. The static horizon never participates
  // in sector LOD or the indirect argument table.
  private func uploadClipped(_ kit: QuarterStreetscape, chunk: Int = HorizonBatch.cap) throws -> [PlayDraw] {
    guard Self.cullRegion || DenseCoast.enabled else { return try upload(kit) }
    var draws = [PlayDraw]()
    for finish in QuarterStreetscape.Finish.allCases {
      guard let vertices = kit.batches[finish] else { continue }
      guard chunk > 0, chunk.isMultiple(of: 3), vertices.count.isMultiple(of: 3) else { throw QuarterDrawError.resource }
      for start in stride(from:0,to:vertices.count,by:chunk) {
        let batch = Array(vertices[start..<min(start+chunk,vertices.count)])
        var part = QuarterStreetscape()
        let indexed = (Self.continuousTerrain || DenseCoast.enabled) && finish == .distantLand ? HorizonBatch(batch) : nil
        part.batches[finish] = indexed?.vertices ?? batch
        guard var draw = try upload(part).first else { throw QuarterDrawError.allocation }
        if let indexed {
          guard let buffer = device.makeBuffer(bytes:indexed.indices,
            length:indexed.indices.count * MemoryLayout<UInt16>.stride) else { throw QuarterDrawError.allocation }
          draw.indices = buffer
          draw.count = indexed.indices.count
        }
        if Self.cullRegion { draw.clipBounds = sectorBounds(batch,finish) }
        draws.append(draw)
      }
    }
    return draws
  }

  private func upload(_ kit: QuarterStreetscape, sectorBoundsEnabled: Bool = false, city: Bool = false) throws -> [PlayDraw] {
    var result: [PlayDraw] = []
    for finish in QuarterStreetscape.Finish.allCases {
      guard var verts = kit.batches[finish], !verts.isEmpty else { continue }
      let coarse = sectorBoundsEnabled && Self.lodRegion
        ? kit.coarseVertexCount(for: finish, vertices: &verts) : nil
      guard
        let vb = device.makeBuffer(
          bytes: verts, length: verts.count * MemoryLayout<QuarterVertex>.stride)
      else { throw QuarterDrawError.allocation }
      let rough: Float = finish == .window ? 0.18 : finish == .metal ? 0.46 : finish == .bungalowCeramic ? 0.24 : 0.8
      let metal: Float = finish == .metal ? 0.67 : 0
      // Ground already owns a mineral colour map. Reuse the two detail
      // slots for the field's normal/roughness and turf colour/AO maps.
      let turf = finish == .regionalGround && Self.regionalLook(layout) && Self.regionalSurfaces
      let relief = finish == .sangamTerrazzo ? sangamTerrazzoNormal
        : (finish == .bungalowLawn || turf) ? bungalowLawnNormal : nil
      result.append(
        PlayDraw(
          cityPlan: city && (Self.cityVisibility(layout) || Self.traceCity)
            ? CityDrawPlan(count:verts.count,active:Self.cityVisibility(layout)) { sectorBounds(verts[$0],finish) }
            : nil,
          clipBounds: sectorBoundsEnabled ? sectorBounds(verts, finish) : nil,
          coarseCount: coarse,
          vertices: vb, count: verts.count, color: [1, 1, 1],
          surface: [
            rough, metal, Float(finish.rawValue),
            finish == .bedroomCurtain ? 0.88 : finish == .cupGlass ? 0.27 : finish == .displayGlass ? 0.13 : finish == .bungalowWater ? 0.62 : finish == .bungalowDamp ? 0.48 : 1,
          ],
          texture: finish == .plaster ? plaster : cityMaterials[finish],
          detailNormal: relief,
          detailRoughness: turf ? cityMaterials[.bungalowLawn] : relief))
    }
    return result
  }

  private func prepareRooms(near position: SIMD2<Float>) throws {
    guard !KavyaBungalow.isLayout(layout) else { return }
    let cell = SIMD2(Int(floor(position.x/8)),Int(floor(position.y/8)))
    guard cell != furnishingCell else { return }
    let center = SIMD2(Float(cell.x)*8+4,Float(cell.y)*8+4)
    let rooms = (CityInteriors.rooms + CityInteriors.galleryRooms).filter {
      $0.interior.bounds.contains(center,margin:20)
    }
    let visible = Set(rooms.map(\.id))
    furnishedRooms = furnishedRooms.filter { visible.contains($0.key) }
    for room in rooms where furnishedRooms[room.id] == nil {
      furnishedRooms[room.id] = try upload(.cityRoom(room))
    }
    nearbyFurnishings = rooms.flatMap { furnishedRooms[$0.id] ?? [] }
    furnishingCell = cell
  }

  // Retain one hull and two detachable lines near the active water sector.
  // Keep its journey in the session so a sector revisit cannot respawn it.
  private func prepareLaunch(_ pose: HarbourRun.LaunchPose) throws {
    let cell = (pose.center - RegionalAtlas.bounds.lower) / RegionalAtlas.sectorSize
    guard activeSectors.payload(RegionalAtlas.Sector(Int(cell.x), Int(cell.y))) != nil else {
      launchDraws = nil
      return
    }
    guard launchDraws == nil else { return }
    var hull = QuarterStreetscape()
    hull.passengerLaunch()
    let lines = try HarbourRun.Line.allCases.map { line in
      var kit = QuarterStreetscape()
      kit.mooring(line)
      return (line, try upload(kit), Self.launchBounds(kit))
    }
    var link = QuarterStreetscape()
    link.ropeLink()
    launchDraws = try LaunchDraws(hull: upload(hull), hullBounds: Self.launchBounds(hull), lines: lines, link: upload(link))
  }

  private func prepareRegion(near p: SIMD2<Float>) throws {
    guard layout.footprint == RegionalAtlas.bounds else { return }
    let coordinate = (p-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
    guard let x = Int(exactly: floor(coordinate.x)), let z = Int(exactly: floor(coordinate.y)) else {
      throw QuarterDrawError.resource
    }
    let anchor = SIMD2(x,z)
    outcrop?.collectUnusedPrefetch()
    guard anchor != sectorAnchor else { return }
    let order = RegionalAtlas.nearby(p), wanted = Set(order)
    let prior = groundAhead?.receipt
    var published = false
    defer { if !published, let prior { groundAhead?.rollback(to:prior) } }
    let staged = try activeSectors.loading(order) { sector in
      if let ahead = groundAhead {
        return try ahead.upload(sector) { try upload($0,sectorBoundsEnabled:Self.cullRegion) }
      }
      let kit = QuarterStreetscape(region:sector)
      guard kit.groundFitsSector else { throw QuarterDrawError.allocation }
      return try upload(kit,sectorBoundsEnabled:Self.cullRegion)
    }
    // Validate staged origins before publishing any geometry or outcrop work.
    let eye = SIMD2<Double>(p)
    for sector in order {
      let lower = SIMD2<Double>(sector.lower) - eye
      guard staged.localCorner(sector, near: eye, limit: Double(Float.greatestFiniteMagnitude))
              == SIMD3<Float>(Float(lower.x), 0, Float(lower.y)) else {
        throw QuarterDrawError.resource
      }
    }
    try outcrop?.prepare(anchor: anchor, active: wanted)
    // Stage the optional cast only with its market sector. Previously submitted
    // frames retain their own buffers through ordinary or Metal 4 completion.
    if let pack = performerPack {
      let market = (SIMD2<Float>(1161,281.25)-RegionalAtlas.bounds.lower)/RegionalAtlas.sectorSize
      if !wanted.contains(RegionalAtlas.Sector(Int(market.x),Int(market.y))) {
        performer.removeAll()
      } else if performer.isEmpty {
        do { performer = try Self.uploadPerformer(pack,device:device) }
        catch { print("Market upload declined. Retaining the original cast.") }
      }
    }
    // Derive the mask from the same committed row-major rectangle as the
    // near draws. Failed loads leave both the previous mask and draws intact.
    if Self.continuousTerrain, let first = order.first, let last = order.last {
      let lo = first.lower, hi = last.lower + RegionalAtlas.sectorSize
      standardTerrainWindow = [lo.x,lo.y,hi.x,hi.y]
    }
    activeSectors = staged
    published = true
    groundAhead?.crossed()
    regionalDraws = order.flatMap { staged.payload($0) ?? [] }
    boxes.removeAll(keepingCapacity:true)
    if Self.gpuRegion, regionalDraws.count <= StaticDrawCullingPass.maximumCount {
      for index in regionalDraws.indices {
        let item = regionalDraws[index]
        guard item.indices == nil, let bounds = item.clipBounds,
              let box = StaticDrawCullingPass.Box(minimum:bounds.minimum, maximum:bounds.maximum,
                                                  vertexCount:item.count,
                                                  coarseVertexCount:item.coarseCount ?? item.count) else { continue }
        regionalDraws[index].indirectIndex = boxes.count
        boxes.append(box)
      }
    }
    sectorAnchor = anchor
  }

  private func targets(width: Int, height: Int, usage: MTLTextureUsage, depthUsage: MTLTextureUsage = .renderTarget, cached: Targets?) throws
    -> Targets
  {
    if let cached, cached.hdr.width == width, cached.hdr.height == height,
       cached.hdr.usage.contains(usage), cached.depth.usage.contains(depthUsage) { return cached }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: ToneMapPass.sceneFormat, width: width, height: height, mipmapped: false)
    descriptor.storageMode = .private
    descriptor.usage = usage
    guard let hdr = device.makeTexture(descriptor: descriptor) else { throw QuarterDrawError.allocation }
    descriptor.pixelFormat = .depth32Float
    descriptor.usage = depthUsage
    guard let depth = device.makeTexture(descriptor: descriptor) else { throw QuarterDrawError.allocation }
    return Targets(hdr: hdr, depth: depth)
  }

  private static let limitMirrorDraws = ProcessInfo.processInfo.environment["MR_MIRROR_CLIP"] != "0"

  /// Tighten only the CPU visibility test. The GPU retains the original
  /// projection, coverage and reflection target. Metal viewport Y points down.
  static func mirrorVisibility(_ vp: simd_float4x4, scissor: MTLScissorRect,
                               width: Int, height: Int) -> simd_float4x4 {
    guard width > 0, height > 0, width <= 1920, height <= 1920,
          scissor.x >= 0, scissor.y >= 0, scissor.width > 0, scissor.height > 0,
          scissor.x <= width-scissor.width, scissor.y <= height-scissor.height else { return vp }
    // Pad the scissor by two pixels for edge quads and rounding.
    let left = max(0,scissor.x-2), right = min(width,scissor.x+scissor.width+2)
    let top = max(0,scissor.y-2), bottom = min(height,scissor.y+scissor.height+2)
    guard right-left < width || bottom-top < height else { return vp }
    var crop = matrix_identity_float4x4
    crop[0].x = Float(width)/Float(right-left)
    crop[1].y = Float(height)/Float(bottom-top)
    crop[3].x = Float(width-right-left)/Float(right-left)
    crop[3].y = Float(top+bottom-height)/Float(bottom-top)
    return crop * vp
  }

  private func reflectionScissor(
    _ viewProjection: simd_float4x4, width: Int, height: Int
  ) -> MTLScissorRect? {
    let extent = QuarterStreetscape.roadHalfExtent
    let y = QuarterStreetscape.roadSurfaceY
    let corners = [
      V4(-extent.x, y, -extent.y, 1), V4(extent.x, y, -extent.y, 1),
      V4(extent.x, y, extent.y, 1), V4(-extent.x, y, extent.y, 1),
    ].map { viewProjection * $0 }
    let size = SIMD2(Float(width), Float(height))
    var lower = SIMD2<Float>(repeating: .infinity)
    var upper = -lower
    func include(_ clip: V4) {
      let pixels = (SIMD2(clip.x, -clip.y) * (0.5 / clip.w) + 0.5) * size
      lower = simd_min(lower, pixels)
      upper = simd_max(upper, pixels)
    }
    // Clip behind-eye corners conservatively before the perspective divide.
    // This plane is closer than the render camera's near clip.
    let minimumW: Float = 0.01
    var previous = corners[3]
    for corner in corners {
      if (corner.w >= minimumW) != (previous.w >= minimumW) {
        let t = (minimumW - previous.w) / (corner.w - previous.w)
        var clipped = previous + (corner - previous) * t
        clipped.w = minimumW
        include(clipped)
      }
      if corner.w >= minimumW { include(corner) }
      previous = corner
    }
    // Allow for ripple displacement, roughness taps and bilinear filtering.
    lower = simd_max(.zero, floor(lower - 6))
    upper = simd_min(size, ceil(upper + 6))
    guard upper.x > lower.x, upper.y > lower.y else { return nil }
    return MTLScissorRect(x: Int(lower.x), y: Int(lower.y),
                          width: Int(upper.x - lower.x), height: Int(upper.y - lower.y))
  }

  private func contactTargets(width: Int, height: Int, cached: ContactTargets?) throws -> ContactTargets {
    if let cached, cached.depth.width == width, cached.depth.height == height { return cached }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: ScreenSpaceContactOcclusionPass.depthFormat, width: width, height: height, mipmapped: false)
    descriptor.storageMode = .private
    descriptor.usage = [.renderTarget, .shaderRead]
    guard let depth = device.makeTexture(descriptor: descriptor) else { throw QuarterDrawError.allocation }
    descriptor.pixelFormat = ScreenSpaceContactOcclusionPass.outputFormat
    guard let visibility = device.makeTexture(descriptor: descriptor) else { throw QuarterDrawError.allocation }
    return ContactTargets(depth: depth, visibility: visibility)
  }

  /// Returns whether this command includes a mirrored road capture before the main scene.
  @discardableResult func encode(
    _ s: QuarterSession, into output: any MTLTexture, command finalCommand: any MTLCommandBuffer,
    profiler: SerialRenderPassProfiler? = nil, upscale: HDRSpatialUpscalePass? = nil,
    reconstruction: RegionalReconstruction? = nil, detail: AdaptiveDetail.Tier = .full, roadReflectionMode: RoadReflectionMode = .bounded, contactEnabled: Bool = true,
    fitTerrainFeet: Bool = true, observation: QuarterViewpoint? = nil, applyHomeFace: Bool = true,
    hidePlayer: Bool = false, accumulateTea: Bool = false, allowRegionalBloom:Bool = false
  ) throws -> Bool {
    if Self.traceCity {
      for i in cityPasses.indices { cityPasses[i] = CityDrawPlan.Report() }
    }
    clipTested = 0
    clipRejected = 0
    clipVertices = 0
    // A completed output alone does not validate upstream scene passes.
    if let previous = submittedFrame, !schedulesScene || !previous.waitForCompletion(timeout: .now()) {
      teaHistory?.reset()
    }
    submittedFrame = nil
    let frame: Metal4Frame?
    if schedulesScene {
      guard #available(macOS 26.0, *) else { throw QuarterDrawError.unavailable }
      let owner = try scheduler ?? Metal4FrameScheduler(device: device)
      scheduler = owner
      frame = try owner.begin()
    } else { frame = nil }
    let command: any MTLCommandBuffer
    if let reconstruction {
      guard upscale == nil, profiler == nil, output.width == reconstruction.width,
            output.height == reconstruction.height, finalCommand.status == .notEnqueued,
            finalCommand.commandQueue === queue else { throw QuarterDrawError.command }
    }
    if useMetal4Scene || reconstruction?.metal4 != nil {
      guard profiler == nil, finalCommand.status == .notEnqueued,
            finalCommand.commandQueue === queue else { throw QuarterDrawError.command }
      guard let producer = queue.makeCommandBuffer() else { throw QuarterDrawError.command }
      command = producer
    } else { command = finalCommand }
    let w = upscale?.inputWidth ?? (reconstruction == nil ? output.width : output.width/2)
    let h = upscale?.inputHeight ?? (reconstruction == nil ? output.height : output.height/2)
    guard (1...8192).contains(w), (1...8192).contains(h) else { throw QuarterDrawError.allocation }
    if let upscale {
      guard upscale.outputWidth == output.width, upscale.outputHeight == output.height
      else { throw QuarterDrawError.allocation }
    }
    let inputUsage: MTLTextureUsage = [.renderTarget, .shaderRead, upscale?.requiredInputUsage ?? reconstruction?.inputUsage ?? []]
    let main = try targets(width: w, height: h, usage: inputUsage,
                           depthUsage:[.renderTarget,reconstruction?.temporal?.requiredDepthUsage ?? []],
                           cached: reconstruction == nil && !useMetal4Scene ? (upscale == nil ? nativeTargets : spatialTargets) : nil)
    if reconstruction == nil && !useMetal4Scene {
      if upscale == nil { nativeTargets = main } else { spatialTargets = main }
    }
    // A restart can land on a previously predicted sector. Invalidate
    // old work before looking up a single payload in the new generation.
    groundAhead?.beginFrame(time:s.time,restart:s.restartCount)
    try prepareRegion(near: s.scene.controlledPose.position)
    groundAhead?.update(at:s.scene.controlledPose.position,velocity:s.groundVelocity,time:s.time,restart:s.restartCount)
    if s.flaskRecipient != nil && chaiFlask.isEmpty {
      var kit = QuarterStreetscape()
      kit.harbourFlask()
      chaiFlask = try upload(kit)
    }
    let launch = s.harbourRun.launch
    if s.regionalMovement { try prepareLaunch(launch) }
    try prepareRooms(near:s.scene.controlledPose.position)
    // Frame-local immutable buffer: Metal retains it for the command's lifetime,
    // so in-flight frames never overwrite a previous garment pose.
    var wardrobeDraws: [PlayDraw] = []
    if let wardrobe = s.wardrobeDisplay {
      if cachedWardrobeKey != wardrobe.renderKey {
        let vertices = wardrobe.vertices()
        guard !vertices.isEmpty, vertices.count <= wardrobe.maximumVertexCount,
              let buffer = device.makeBuffer(bytes: vertices,
                    length: vertices.count * MemoryLayout<QuarterVertex>.stride) else {
          throw QuarterDrawError.allocation
        }
        // Never rewrite the old buffer: previous commands may still retain it.
        cachedWardrobeDraws = [PlayDraw(vertices: buffer, count: vertices.count, color: [1,1,1],
                                       surface: [0.9,0,Float(QuarterStreetscape.Finish.bungalowFabric.rawValue),1])]
        cachedWardrobeKey = wardrobe.renderKey
        wardrobeUploadCount += 1
      }
      wardrobeDraws = cachedWardrobeDraws
    }
    var homeDraw: [(item: PlayDraw, tint: V3, wet: Bool, garment: V4, grip: V4, faceEligible: Bool)] = []
    var homeSample: (buffer: any MTLBuffer, sample: KavyaHomePlayer.Sample)?
    var homeFace: (buffer: any MTLBuffer, rest: any MTLBuffer, sample: KavyaHomePlayer.Sample, strength: Float)?
    var homeGait: (buffer: any MTLBuffer, sample: KavyaHomePlayer.Sample, weight: Float)?
    sampledHomeClip = nil
    sampledHomeFaceClip = nil
    sampledHomeGaitClip = nil
    if let homePlayer, let homeIndices, let homeVertices {
      let relief = s.hygieneReliefPlayback.flatMap { homeClips[$0.name] == nil ? nil : $0 }
      let dressing = relief ?? s.hygieneDressingPlayback ?? s.wardrobeDressing?.playback
      let holdingCup = s.activeHomeAction == nil && s.homePerformance.clip == .idle &&
        (s.bungalowPickup.held || s.visitTea.stage == .carrying || (s.visitTea.stage == .served && s.visitTea.servedSeconds < BungalowVisitTea.servedPause))
      let bodyClip = holdingCup && homeClips["gripCup"] != nil ? "gripCup" : s.homePerformance.clip.rawValue
      let requestedClip = s.bungalowPickup.changing && !s.bungalowPickup.approaching && homeClips["bookReach"] != nil ? "bookReach" :
        (dressing.flatMap { homeClips[$0.name] == nil ? nil : $0.name } ?? bodyClip)
      let performanceClip = homeClips[requestedClip] == nil
        ? (requestedClip == "jumpHigh" ? "jump" : requestedClip == "giveCup" ? "reach" : "idle") : requestedClip
      let socialExpression = KavyaBungalow.isLayout(layout) ? s.bungalowNeighbors.playerExpression : nil
      let socialClip = socialExpression?.clip
      let selectedExpression = Self.availableHomeExpression(social:socialClip, manual:s.homeAppearance.expression.clip) {
        homeClips[$0] != nil
      }
      let clip = performanceClip == "idle" ? (selectedExpression ?? performanceClip) : performanceClip
      let playbackTime = clip == performanceClip
        ? (clip == "bookReach" ? s.bungalowPickup.clipTime : dressing?.name == clip ? dressing!.time : s.homePerformance.time)
        : clip == socialClip ? s.bungalowNeighbors.expressionAge : max(0, s.time - s.homeAppearance.expressionStartedAt)
      guard let sample = homePlayer.sample(clip: clip, time: playbackTime),
            let buffer = homeClips[sample.clip] else { throw QuarterDrawError.invalidPose }
      if applyHomeFace, let action = s.activeHomeAction, action.clip == s.homePerformance.clip,
         let expression = BungalowExpressionOverlay.target(for:action),
         let faceBuffer = homeClips[expression.clip], let rest = homeClips["idle"],
         let faceSample = homePlayer.sample(clip:expression.clip,time:expression.time) {
        homeFace = (faceBuffer,rest,faceSample,min(1,max(0,s.homePerformance.time/0.25)))
        sampledHomeFaceClip = expression.clip
      }
      if dressing == nil, clip == s.homePerformance.clip.rawValue,
         let blend = s.homePerformance.gaitBlend,
         let oldBuffer = homeClips[blend.clip.rawValue],
         let oldSample = homePlayer.sample(clip:blend.clip.rawValue,time:blend.time),
         oldSample.clip == blend.clip.rawValue {
        homeGait = (oldBuffer,oldSample,blend.weight)
        sampledHomeGaitClip = oldSample.clip
      }
      let leftGrip = homePlayer.handPosition(for:sample,right:false)
      let rightGrip = homePlayer.handPosition(for:sample,right:true)
      let grip: V4
      if dressing?.name == clip, let leftGrip, let rightGrip {
        grip = V4((leftGrip + rightGrip) * 0.5, 1)
      } else { grip = .zero }
      for part in homePlayer.parts {
        if let layer = part.layer {
          let wardrobeProgress = s.wardrobeGarmentProgress(layer)
          let isTransitioning = s.wardrobeDressing?.layer == layer
          if (!s.homeAppearance.isVisible(layer) && !isTransitioning) || wardrobeProgress >= 1 ||
             (!s.usesKneeHeightClothing && s.hygieneGarmentProgress(layer) >= 1) { continue }
          if layer == .footwear && s.homeRoutineIsPerforming &&
             (s.activeHomeAction == .swim || s.activeHomeAction == .sleepBed) { continue }
        }
        let item = part.layer.flatMap { layer -> BungalowAppearance.Item? in
          guard layer != .footwear else { return nil }
          if let change = s.wardrobeDressing, change.layer == layer,
             change.replacing && change.elapsed < change.duration { return change.previousItem }
          return s.homeAppearance.selectedItem(for:layer)
        }
        if let layer = part.layer {
          if let variant = part.variant {
            if item?.variant != variant { continue }
          } else if let selected = item?.variant,
                    homePlayer.parts.contains(where: { $0.layer == layer && $0.variant == selected }) {
            continue
          }
        }
        let wet = part.layer.flatMap { layer in item.map { BungalowHygieneVisuals.isWet(layer,itemID:$0.id,wetItemIDs:s.hygiene.wetItemIDs) } } ?? false
        let tint = item?.color ?? V3(repeating: 1)
        let finish = part.skin?.finish ?? Float(item?.textile.rawValue ?? 0)
        let skinTexture = part.skin.map { homeSkinTextures[$0.textureIndex] }
        let draw = PlayDraw(vertices: homeVertices, indices: homeIndices, offset: part.range.lowerBound * 2,
                            count: part.range.count, color: [1,1,1], surface: [0.82,0,finish,1],texture:skinTexture)
        let garment: V4 = part.layer.map { layer in
          if s.usesKneeHeightClothing {
            if relief != nil { return .zero }
            // Legacy private packs apply a modest knee-height gather in the shader.
            return [0,0,4,s.hygieneGarmentProgress(layer)]
          }
          let strand = s.hygieneGarmentDynamics.sample(layer)
          let upper: Float = (layer == .outerTop || layer == .innerTop) ? 1 : 0
          let kind = upper + (s.wardrobeDressing?.layer == layer ? 2 : 0)
          let wardrobe = s.wardrobeGarmentProgress(layer)
          return [max(strand.waist,wardrobe*0.72),max(strand.hem,wardrobe*0.72),kind,
                  max(s.hygieneGarmentProgress(layer),wardrobe)]
        } ?? .zero
        homeDraw.append((draw, tint, wet, garment, grip, part.layer == nil))
      }
      homeSample = (buffer, sample)
      sampledHomeClip = sample.clip
    }
    let passCenter = SIMD2(passOccluders.origin.x, passOccluders.origin.z)
    let nearRocks = outcrop != nil && simd_distance_squared(s.scene.controlledPose.position, passCenter) < 120*120
    let view = observation ?? s.visitShotViewpoint() ?? QuarterViewpoint.follow(s, occluders: nearRocks ? passOccluders : occluders)
    let target = view.target
    let eye = view.eye
    encodedEye = eye
    sampledSoles = false
    var u = PlayUniform()
    u.quality.x = Float(detail.rawValue)
    u.quality.y = Self.regionalLook(layout) ? 1 : 0
    u.quality.w = u.quality.y > 0 && Self.regionalSurfaces ? 1 : 0
    u.terrainWindow = standardTerrainWindow
    if RegionalAtlas.rebuilt, let anchor = sectorAnchor {
      let lo = RegionalAtlas.Sector(anchor.x-2,anchor.y-2).lower
      let hi = RegionalAtlas.Sector(anchor.x+3,anchor.y+3).lower
      if DenseCoast.enabled {
        let window = DenseCoast.window(anchor.x,anchor.y)
        let min = window.first.lower, max = window.last.lower + RegionalAtlas.sectorSize
        u.regionalWindow = [min.x,min.y,max.x,max.y]
      } else {
        u.regionalWindow = [lo.x,lo.y,hi.x,hi.y]
      }
      if RegionalAtlas.enhanced {
        u.living.w = RegionalAtlas.CoastMarket.detailed ? 3 : (RegionalAtlas.CoastMarket.enabled ? 2 : 1)
        u.living.y = s.time
        // Skip local material bindings and the glass pass outside the block.
        // The exposure transition ends at 111 m. Keep the full frontage
        // active beyond that range for oblique street approaches.
        if RegionalAtlas.CoastMarket.showcase,
           simd_distance_squared(SIMD2(eye.x,eye.z),SIMD2(1184,286)) < 240*240 {
          let levels = RegionalAtlas.CoastMarket.floorLevels
          u.shopFloors = [levels[0],levels[1],1,0]
          let points = MarketContacts(s, pack: performer.isEmpty ? nil : performerPack)
          u.shoes = points.shoes
          u.walkers = points.walkers
          u.marketCar = points.car
          u.marketAxle = points.axle
          sampledSoles = (0..<4).allSatisfy { points.shoes[$0].w == 1 }
          if let finishes {
            let wood = finishes.surfaces[0], paving = finishes.surfaces[1]
            u.shopFloors.w = 1
            u.timber = wood.base
            u.timberLayer = wood.deposit
            u.timberDetail = wood.parameters
            u.stone = paving.base
            u.stoneLayer = paving.deposit
            u.stoneDetail = paving.parameters
          }
        }
      }
    }
    // Specialize away market sampling, lighting and derivatives elsewhere.
    let localShading = u.shopFloors.z > 0 ? shopShading ?? shading : shading
    let opaqueShading = u.shopFloors.z > 0 ? opaqueShopShading : solidShading
    let localGlass = u.shopFloors.z > 0 ? shopGlass ?? glass : glass
    let windowNearby = !patilBlind.isEmpty && simd_distance_squared(s.scene.controlledPose.position,PatilWindow.center) < 34*34
    let blindDrop = 0.08+(PatilWindow.top-PatilWindow.bottom-0.08)*s.blindPosition
    if windowNearby {
      u.homeWindow = V4(PatilWindow.center.x,PatilWindow.top,PatilWindow.fixture.y,PatilWindow.halfWidth)
      u.homeOpening = V4(PatilWindow.bottom,PatilWindow.top-blindDrop,PatilWindow.room.aisle.y-5.1,PatilWindow.room.aisle.x)
    }
    let blindModel = translate([PatilWindow.center.x,PatilWindow.top,PatilWindow.fixture.y-0.047])
      * simd_float4x4(diagonal:[1,blindDrop,1,1])
    if TeaStudy.enabled && !KavyaBungalow.isLayout(layout) {
      s.teaStudy.apply(to: &u, player: s.scene.player.position, resident: s.dev.position,
                       staffPresent: s.devAtWork)
    } else if u.quality.w > 0 {
      s.teaStudy.applyTracks(to: &u)
    }
    u.teaMinimum = teaDaylight.minimum
    u.teaMaximum = teaDaylight.maximum
    if KavyaBungalow.isLayout(layout) {
      u.roomLight = V4(50,2.65,0,0)
      u.roomBounds = V4(KavyaBungalow.house.lower.x,KavyaBungalow.house.lower.y,
                        KavyaBungalow.house.upper.x,KavyaBungalow.house.upper.y)
    } else if let room = InhabitedRooms.nearestFixture(to: s.scene.controlledPose.position) {
      u.roomLight = V4(room.fixture, room.floor)
      u.roomBounds = V4(room.bounds.lower.x, room.bounds.lower.y, room.bounds.upper.x, room.bounds.upper.y)
    }
    if layout.footprint == RegionalAtlas.bounds {
      let shop = RegionalShops.sangam
      let bounds = shop.interior.bounds
      let door = shop.interior.doorway
      let canopy = SangamStorefront.canopyBounds(shop)
      u.shopBounds = V4(bounds.lower.x, bounds.lower.y, bounds.upper.x, bounds.upper.y)
      u.shopDoor = V4(bounds.lower.x, door.lower.y, door.upper.y, shop.floorY + 2.45)
      u.shopCanopy = V4(canopy.lower.x, canopy.lower.y, canopy.upper.x, canopy.upper.y)
      u.shopHeight = V4(shop.floorY, shop.floorY + RegionalShops.ceilingHeight,
                        shop.floorY + SangamStorefront.outerCanopyHeight,
                        shop.floorY + SangamStorefront.innerCanopyHeight)
    }
    let aspect = Float(output.width) / Float(output.height)
    // A wider lens fits both people and the cup in the narrow hall.
    let shotLens = observation == nil && s.visitShotViewpoint() != nil
    // Preserve the width of the two-shot in the resizable native window.
    let sy: Float = shotLens ? min(1,aspect / (16.0/9.0)) / tan(0.64) : 1 / tan(0.50)
    let near: Float = 0.045
    let far: Float = layout.footprint == RegionalAtlas.bounds ? 7500 : 290
    let projection = simd_float4x4(
      columns: (
        [sy / aspect, 0, 0, 0], [0, sy, 0, 0], [0, 0, far / (near - far), -1],
        [0, 0, near * far / (near - far), 0]
      ))
    u.vp = projection * look(eye, target)
    let marketHistory = u.shopFloors.z > 0 && simd_distance_squared(eye,[1172,0,279]) < 80*80
      && (observation == nil || accumulateTea)
    if let reconstruction, reconstruction.vehicleMotion, observation == nil {
      reconstruction.prepareDrive(eye:eye,target:target)
    }
    let unjittered = u.vp
    if let reconstruction, reconstruction.temporal != nil {
      var shift = matrix_identity_float4x4
      shift.columns.3.x = 2 * reconstruction.jitter.x / Float(w)
      shift.columns.3.y = -2 * reconstruction.jitter.y / Float(h)
      u.vp = shift * u.vp
    }
    let history = reconstruction == nil && upscale == nil && !hidePlayer && ((accumulateTea && s.observingTea) || marketHistory)
      ? teaHistory : nil
    if let history {
      u.vp = history.prepare(camera:u.vp,time:s.time,width:w,height:h,command:finalCommand)
    } else { teaHistory?.reset() }
    u.inverseVP = u.vp.inverse
    u.eye = V4(eye, 1)
    if outcrop?.cliffMaps != nil {
      // XZ origin, exposure radius in metres, and tile repeats per metre.
      u.bedrock = [passCenter.x, passCenter.y, 160, 1 / 1.5]
    }
    let cover = s.weather.cover
    let rain = s.weather.rain
    guard let climate = s.weather.atmosphere(dusk: s.dusk) else { throw QuarterDrawError.invalidAtmosphere }
    u.lowlandAir = V4(climate.linearHazeColor, climate.extinctionPerMeter)
    if u.quality.y > 0 {
      u.lowlandAir *= V4(0.84, 0.95, 1.12, 1)
      u.lowlandAir.w = s.weather.regionalExtinction(climate)
    }
    let wetness = climate.wetness
    if LivingStudy.enabled {
      u.living = [1,s.time,0,RegionalAtlas.landscape ? u.living.w : 0]
      let cars = s.avenue.cars
      func positions(_ i: Int) -> V4 {
        func contact(_ car: AvenueLife.Car) -> SIMD2<Float> {
          s.avenue.visible(car,from:s.scene.controlledPose.position) ? car.position : [1000,1000]
        }
        let a = contact(cars[i]), b = contact(cars[i+1])
        return [a.x,a.y,b.x,b.y]
      }
      u.trafficA = positions(0)
      u.trafficB = positions(2)
    }
    if launchDraws != nil {
      u.launch = [launch.center.x, launch.center.y, launch.heading, launch.speed]
      if launch.speed > 0 { (u.washNear, u.washFar) = Mooring.wash(s.harbourRun) }
    }
    u.weather = [cover, rain, wetness, s.weather.seconds]
    let lightTarget = V3(round(target.x * 16) / 16, QuarterSession.floor(at:[target.x,target.z])+2, round(target.z * 16) / 16)
    let sun = simd_normalize(
      simd_mix(V3(-0.54, 0.80, -0.28), V3(-0.77, 0.34, 0.31), V3(repeating: s.dusk)))
    u.sunlight = V4(sun, s.dusk)
    let lightView = look(lightTarget + sun * 46, lightTarget)
    u.light = simd_float4x4(diagonal: [1 / 26, 1 / 26, -1 / 92, 1]) * lightView
    u.interaction = [s.teaReach, s.teaFill, s.dispensing ? 1 : 0, 0]
    u.posture = [s.squat, s.legPosePhase, 0, QuarterExpression.eyelid(at: s.time)]
    u.motion = [s.crouch, s.stride, s.gaitBlend, s.scene.driving ? 1 : 0]
    u.phase = [s.time / 3.4, s.gait / (2 * Float.pi), 0, 0]
    if KavyaBungalow.isLayout(layout) { u.bungalowLighting = s.bungalowActivities.lights }
    let car = s.scene.car
    let f = s.scene.driving ? car.forward : SIMD2<Float>.zero
    u.carLamps = [car.position.x, car.position.y, f.x, f.y]
    if DistrictStudy.enabled {
      u.districtStudy = [1, car.forward.x, car.forward.y, s.scene.driving ? min(1,max(0,s.scene.speed)/8) : 0]
    } else if s.avenue.isRegional {
      u.districtStudy = [0,car.forward.x,car.forward.y,s.scene.driving ? min(1,max(0,s.scene.speed)/8) : 0]
    }
    let flatCar = translate([car.position.x, 0, car.position.y]) * rotate(-car.heading, [0, 1, 0])
    func contact(_ x: Float, _ z: Float) -> Float {
      let point = flatCar * V4(x, 0, z, 1)
      return QuarterSession.floor(at: [point.x, point.z])
    }
    let leftFront = contact(-0.793, -1.26)
    let rightFront = contact(0.793, -1.26)
    let leftRear = contact(-0.793, 1.26)
    let rightRear = contact(0.793, 1.26)
    let rise = (leftFront + rightFront + leftRear + rightRear) / 4
    let roll = atan2(rightFront + rightRear - leftFront - leftRear, 3.172)
    let incline = atan2(leftFront + rightFront - leftRear - rightRear, 5.04)
    if s.avenue.isRegional && !DistrictStudy.enabled {
      u.wheelPlane = [rise,tan(incline),tan(roll),s.brakeLights ? 2 : 1]
      u.commuterFrames = s.avenue.contactFrames(from:s.scene.controlledPose.position,eye:[eye.x,eye.z])
    }
    let attitude = rotate(roll, [0, 0, 1]) * rotate(incline, [1, 0, 0])
    let chassis = flatCar * translate([0, rise, 0]) * attitude
    let modelCar = DistrictStudy.enabled || s.avenue.isRegional
      ? chassis * QuarterHatchDetail.loadTransform(roll: s.rollLoad, pitch: s.pitchLoad, enabled: true)
      : chassis * rotate(s.rollLoad, [0, 0, 1]) * rotate(s.pitchLoad, [1, 0, 0])
    var seatBlend: Float = s.scene.driving ? 1 : 0
    let driverAnchor = DriverEntry.seat
    let playerFloor = QuarterSession.floor(at: s.scene.player.position, layout: layout)
    var modelPlayer =
      s.scene.driving
      ? modelCar * translate(driverAnchor) * rotate(.pi, [0, 1, 0])
      : translate([
        s.scene.player.position.x, playerFloor + s.jumpHeight,
        s.scene.player.position.y,
      ]) * rotate(.pi - (homePlayer == nil ? s.facing : (observation?.playerFacing ?? s.facing)), [0, 1, 0])
    if homePlayer != nil && KavyaBungalow.isLayout(layout), homeClips[s.homePerformance.clip.rawValue] != nil {
      modelPlayer.columns.3 += V4(s.homePoseOffset, 0)
    }
    var doorAngle: Float = 0
    if let t = s.transfer, let entry = t.entry {
      let pose = entry.frame(t.progress)
      seatBlend = pose.seat
      doorAngle = pose.door
      modelPlayer = modelCar * translate(pose.root) * rotate(pose.turn, [0, 1, 0])
      u.motion = [0, pose.walk, 0, pose.seat]
      u.phase.y = pose.cycle
      u.posture.z = pose.reach
    } else if let t = s.transfer {
      let progress = 1 - t.progress
      let actual =
        modelCar.inverse * V4(t.outside.x, QuarterSession.floor(at: t.outside), t.outside.y, 1)
      let start = V3(actual.x, actual.y, actual.z)
      let midway = V3(1.48, 0, start.z)
      let threshold = V3(1.39, 0, 0.20)
      func ease(_ x: Float) -> Float {
        let k = min(1, max(0, x))
        return k * k * (3 - 2 * k)
      }
      let approach = simd_mix(start, midway, V3(repeating: ease(progress / 0.22)))
      let beside = simd_mix(approach, threshold, V3(repeating: ease((progress - 0.22) / 0.23)))
      seatBlend = ease((progress - 0.45) / 0.48)
      // Seated samples are pelvis-relative. Blend the origin with the pose
      // so the planted standing feet do not jump to the driver anchor.
      let p = simd_mix(beside, driverAnchor, V3(repeating: seatBlend))
      let offset = atan2(sin(car.heading - t.heading), cos(car.heading - t.heading))
      modelPlayer =
        modelCar * translate(p) * rotate(.pi + offset * (1 - ease(progress / 0.53)), [0, 1, 0])
      doorAngle = 1.04 * ease(progress / 0.35) * (1 - ease((progress - 0.76) / 0.24))
    }
    u.motion.w = seatBlend
    let steering = DriverSteeringPose(frontWheelAngle: s.steerAngle)
    let modelSteering = modelCar * steering.transform
    var joints = PlayerJointUniform(session: s, lookRig: lookRig, seatedBlend: seatBlend, steering: steering)
    var inactiveFit = QuarterFootFit()
    var activeFit = QuarterFootFit()
    // Each active identity owns one palette per encoded frame. Reflection,
    // shadows and the scene consume the same sample, even when several
    // actors share the immutable mesh asset. Never cache across frames.
    func facialResponse(_ gesture: Float, recipient: Bool) -> Float {
      guard let exchange = s.chaiExchange else { return gesture }
      return max(gesture,exchange.acknowledgement(s.time-exchange.started,recipient:recipient))
    }
    var regionalSamples: [String:(RegionalRigActor,[simd_float4x4])] = [:]
    var driverHips = [String:V3]()
    var handContacts = [String:V3]()
    var deliveryHandset: simd_float4x4?
    var rejectedRegionalSamples = Set<String>()
    sampledRegionalActorCount = 0
    rejectedRegionalActorCount = 0
    func sampleRegional(_ name: String, id: String, _ input: RegionalSkeletalMotion.Input,
                        steering: Float? = nil, hand: HarbourGrip.Action? = nil)
      -> (RegionalRigActor,[simd_float4x4])? {
      if let cached = regionalSamples[id] { return cached }
      guard let actor = regionalRigDraws[name], !rejectedRegionalSamples.contains(id) else { return nil }
      let sampled: [simd_float4x4]?
      if let steering {
        if let seat = CommuterSeat(actor.motion,steering:steering,look:input) {
          driverHips[id] = seat.pelvis
          sampled = actor.motion.skeleton.skinningMatrices(for:seat.pose)
        } else { sampled = nil }
      } else if let hand, let fit = HarbourGrip(actor.motion,input:input,action:hand) {
        handContacts[id] = fit.contact
        if id == "player", s.flaskRecipient == false, s.phonePoseWeight>0.001,
           let phone = DeliveryHandset(actor.motion,holding:fit.pose,weight:s.phonePoseWeight) {
          deliveryHandset = KavyaSkeletalPlayer.phoneTransform(socket:phone.socket,weight:s.phonePoseWeight)
          sampled = actor.motion.skeleton.skinningMatrices(for:phone.pose)
        } else {
          sampled = actor.motion.skeleton.skinningMatrices(for:fit.pose)
        }
      } else {
        sampled = actor.motion.palette(input:input)
      }
      guard var palette = sampled, palette.count == actor.jointCount else {
        rejectedRegionalSamples.insert(id)
        rejectedRegionalActorCount += 1
        return nil
      }
      if !actor.eyes.isEmpty {
        let gaze = id == "player" ? s.greetingEyes :
          (s.replyingResident.map { id == "resident.\($0)" } == true ? s.replyEyes : nil)
        let head = actor.fittedLids ? CompactPortrait.socket(neck:palette[4],head:palette[5]) : palette[5]
        let center = (actor.eyes[0].pivot + actor.eyes[1].pivot) * 0.5
        for eye in actor.eyes {
          let pivot = eye.pivot
          guard let gaze, gaze.fixation != nil else { palette.append(head); continue }
          let rotation = simd_float4x4(gaze.rotation(offset: pivot - center, axis: eye.axis))
          palette.append(head * translate(pivot) * rotation * translate(-pivot))
        }
      }
      regionalSamples[id] = (actor,palette)
      sampledRegionalActorCount += 1
      return (actor,palette)
    }
    // Preserve the original phone path outside a delivery. While carrying
    // the flask the other arm checks the phone on the same 52-joint body.
    // The explicit imported-performer study retains its legacy sole probe.
    let regionalPlayerEligible = !hidePlayer && !s.scene.driving && s.transfer == nil
      && s.teaReach <= 0.001 && (s.phonePoseWeight <= 0.001 || s.flaskRecipient == false)
      && ProcessInfo.processInfo.environment["MR_PERFORMER_STUDY"] != "1"
    let atWheel = s.regionalMovement && !hidePlayer && s.scene.driving && s.transfer == nil &&
      !RegionalSkinnedCast.highFidelityHero && regionalRigDraws["kavya"]?.jointCount == 52
    let driver = atWheel ? sampleRegional("kavya",id:"player",
      .init(bodyAngles:s.upperBody.angles,headAngles:s.upperBody.headAngles,
            neckRoll:s.upperBody.neckRoll,ribYaw:s.upperBody.ribYaw),steering:s.steerAngle) : nil
    let newPlayer = regionalPlayerEligible ? sampleRegional("kavya",id:"player",
      .init(cycle:s.gait/(2 * .pi),weight:s.stride,gait:s.gaitBlend,idlePhase:s.time/3.4,
            turn:s.regionalTurnWeight,crouch:s.crouch,jump:s.legPosePhase,
            landingHandWeight:s.landingHandWeight,squat:s.squat,gesture:s.kavyaGreetingWeight,model:fitTerrainFeet ? modelPlayer : nil,
            bodyAngles:s.upperBody.angles,headAngles:s.upperBody.headAngles,
            neckRoll:s.upperBody.neckRoll,ribYaw:s.upperBody.ribYaw),
      hand:s.harbourGrip(recipient:false,model:modelPlayer)) : driver
    if let pelvis = driverHips["player"] { modelPlayer = modelPlayer * translate(-pelvis) }
    let mooringLinks = launchDraws == nil ? [] : Mooring.movement(s.harbourRun,hand:handContacts["player"].map { grip in
      let v = modelPlayer * V4(grip,1)
      return V3(v.x,v.y,v.z)
    })
    func regionalWalkInput(_ presentation: RegionalLocomotion.Sample?, pace: Float, cycle: Float,
                           model: simd_float4x4, gait: Float = 0, turn: Float = 0,
                           seat: Float = 0, gesture: Float = 0) -> RegionalSkeletalMotion.Input {
      .init(cycle:presentation?.cycle ?? cycle,weight:presentation?.weight ?? pace,
            gait:gait,idlePhase:presentation?.idlePhase ?? s.time/3.8,
            turn:presentation?.turn ?? turn,seat:seat,gesture:gesture,model:model)
    }
    func residentSample(_ actor: RegionalLife.Local)
      -> (simd_float4x4, RegionalLocomotion.Sample?, Float, (RegionalRigActor,[simd_float4x4])?) {
      let p = actor.pose.position
      let actorMotion = actor.surveyOverride ? nil : s.actorMotion("resident.\(actor.index)")
      let model=translate([p.x,QuarterSession.floor(at:p),p.y])*rotate(.pi-(actorMotion?.heading ?? actor.pose.heading),[0,1,0])
      let name = RegionalResident.roster[actor.index].name.lowercased()
      let gait = RegionalLocomotion.gait(for:simd_length(actor.pose.velocity))
      let gesture: Float = actor.index == 0 ? s.idrisGreetingWeight : 0
      let rig = sampleRegional(name,id:"resident.\(actor.index)",
          regionalWalkInput(actorMotion,pace:actor.pose.pace,cycle:actor.pose.cycle,model:model,
                            gait:gait,turn:actor.pose.turn,gesture:gesture),
          hand:actor.index == 0 ? s.harbourGrip(recipient:true,model:model) : nil)
      return (model,actorMotion,gesture,rig)
    }
    // The market and quay use disjoint contact slots. Sample before the
    // first terrain draw and reuse the same pose in every pass this frame.
    if s.regionalMovement, abs(eye.x-2170)<105, abs(eye.z-405)<85 {
      if let (actor,palette) = newPlayer {
        u.playerSoles = actor.motion.shoeContacts(palette,model:modelPlayer)
      }
      if let idris = s.regionalLife.local.first(where: { $0.index == 0 }) {
        let (model,_,_,sample) = residentSample(idris)
        if let (actor,palette) = sample {
          u.shoes = actor.motion.shoeContacts(palette,model:model)
        }
      }
    }
    let useRegionalPlayer = newPlayer != nil
    let footResult = !useRegionalPlayer && fitTerrainFeet && homePlayer == nil
      ? footContact.solve(s,model:modelPlayer,floorHeight:playerFloor) : nil
    let useSkeletal = !useRegionalPlayer && skeletalPlayer != nil && footResult?.fit.enabled.x != 1 &&
      KavyaSkeletalPlayer.supported(
        stridePace: s.gaitBlend, seated: seatBlend, gesture: s.kavyaGreetingWeight,
        tea: s.teaReach, jump: s.jumpHeight, legPose: s.legPosePhase, squat: s.squat)
    if !useSkeletal && !useRegionalPlayer, let footResult {
      activeFit = footResult.fit
      modelPlayer.columns.3.y += footResult.hipOffset
    }
    if u.shopFloors.z > 0, !hidePlayer, !s.scene.driving, s.transfer == nil, homePlayer == nil, !useSkeletal,
       !useRegionalPlayer, s.jumpHeight == 0, s.legPosePhase <= 0, s.teaReach == 0 {
      for leg in 0..<2 {
        let stance = footContact.stance(leg,s)
        let shoe = modelPlayer * (leg == 0 ? activeFit.leftShoe : activeFit.rightShoe)
        u.playerSoles[leg*2] = shoe * V4(stance.heel,1)
        u.playerSoles[leg*2+1] = shoe * V4(stance.toe,1)
      }
    }
    let hinge = DriverEntry.hinge
    let modelDoor = modelCar * translate(hinge) * rotate(doorAngle, [0, 1, 0]) * translate(-hinge)
    let phoneData = photoKavyaPhone != nil && s.phonePoseWeight > 0
      ? V4(s.phonePoseWeight, 0, Float(s.cityClock.minute), Float(s.phoneWeatherCode))
      : V4.zero
    let skeletalFrame: (palette: [simd_float4x4], phone: simd_float4x4)?
    if let player = skeletalPlayer, useSkeletal {
      skeletalFrame = player.transforms(time: s.time, cycle: s.gait / (2 * .pi),
        stride: s.stride, crouch: s.crouch, phone: s.phonePoseWeight)
    } else {
      skeletalFrame = nil
    }
    sampledSkeletalJointCount = newPlayer?.0.jointCount ?? skeletalFrame?.palette.count ?? 0
    let head = modelPlayer * V4(0,1.65,0,1)
    let usePortrait = !nearActor.isEmpty && simd_distance_squared(V4(eye,1),head) < 16
    // Use the same four transforms for every color, depth and motion draw.
    var wheelModels = [simd_float4x4]()
    if !KavyaBungalow.isLayout(layout) {
      for z: Float in [-1.26,1.26] {
        for side: Float in [-1,1] {
          let steering: Float = z < 0 ? -s.steerAngle : 0
          let wheel = flatCar * translate([side * 0.793, contact(side * 0.793, z) + QuarterSession.tire, z])
            * attitude * rotate(steering, [0, 1, 0]) * rotate(-s.wheelAngle, [1, 0, 0])
          wheelModels.append(wheel)
        }
      }
    }
    func submit(_ producer: any MTLCommandBuffer) throws {
      if let frame { return try frame.submit(producer) }
      let done = DispatchSemaphore(value:0)
      producer.addCompletedHandler { _ in done.signal() }
      producer.commit()
      guard done.wait(timeout:.now() + .seconds(3)) == .success, producer.status == .completed
      else { throw QuarterDrawError.command }
    }
    func indirect(_ matrix: simd_float4x4) throws -> (any MTLBuffer)? {
      guard !boxes.isEmpty, let gpuCulling else { return nil }
      guard let compute = useMetal4Scene ? queue.makeCommandBuffer() : command else { throw QuarterDrawError.command }
      try frame?.prepare(compute)
      let buffer = Self.lodRegion
        ? gpuCulling.encode(command:compute,boxes:boxes,matrix:matrix,eye:eye,coarseBeyond:125)
        : gpuCulling.encode(command:compute,boxes:boxes,matrix:matrix)
      guard let args = buffer else {
        if frame != nil { try submit(compute) }
        return nil
      }
      if useMetal4Scene { try submit(compute) }
      indirectPasses &+= 1
      return args
    }
    func scene(_ enc: SceneDrawEncoder, pass: CityDrawPlan.Pass, depthOnly: Bool, uniforms: PlayUniform,
               arguments: (any MTLBuffer)?, mirrorClip: simd_float4x4? = nil, hairPixelScale: Float = 0, rockDepth: simd_float4x4? = nil,
               depthPipelines: (ordinary: any MTLRenderPipelineState, rigid: any MTLRenderPipelineState)? = nil) {
      enc.setVertexBytes(&joints, length: MemoryLayout<PlayerJointUniform>.stride, index: 5)
      var defaultPalette = identity
      enc.setVertexBuffer(bodyLegWeights, offset: 0, index: 8)
      enc.setVertexBytes(&defaultPalette, length: MemoryLayout<simd_float4x4>.stride, index: 9)
      enc.setVertexBuffer(bodyLegWeights, offset:0, index:6)
      enc.setVertexBuffer(bodyLegWeights, offset:0, index:7)
      // Non-home draws bind valid placeholders for the optional home streams.
      enc.setVertexBuffer(poseBuffer, offset: 0, index: 10)
      enc.setVertexBuffer(poseBuffer, offset: 0, index: 11)
      enc.setVertexBuffer(poseBuffer, offset: 0, index: 12)
      enc.setVertexBuffer(poseBuffer, offset: 0, index: 13)
      enc.setVertexBuffer(poseBuffer, offset: 0, index: 14)
      let clipMatrix = rockDepth ?? uniforms.vp
      let staticMatrix = mirrorClip ?? clipMatrix
      let usePlanes = Self.planeRegion
      let clipPlanes = (usePlanes || Self.cityVisibility(layout)) ? StaticClipPlanes(worldToClip: staticMatrix) : nil
      var currentSurface = localShading
      var currentDepth = depthPipelines?.ordinary
      let rigidColor = rigidColorPasses
      // The reflection has its own projection and scissor. Never borrow
      // the main camera's visibility decision for another pass.
      let outside = !depthOnly && (outdoorPortrait != nil || outdoorSurfaces != nil)
        && Self.excludesTeaRoom(clipPlanes,minimum:uniforms.teaMinimum,maximum:uniforms.teaMaximum)
      let exterior = outside ? outdoorSurfaces : nil
      let activeVariants = uniforms.shopFloors.z > 0
        ? (marketHistory ? marketVariants : nil) : districtVariants
      let extraVariants = uniforms.shopFloors.z > 0 ? nil : districtExtraVariants
      let cast = uniforms.shopFloors.z > 0 ? nil : castVariants
      func draw(
        _ items: [PlayDraw], _ model: simd_float4x4, _ animatedCount: Int,
        primeDepth: Bool = false, transparent: Bool = false, residentPose: Bool = false, walker: (pace:Float,cycle:Float)? = nil,
        scheduledDev: (pace:Float,cycle:Float)? = nil, tint: V3 = [1, 1, 1], outfit: CityHouseholds.Style? = nil, cheek: SIMD2<Float> = .zero, climate: V4 = .zero,
        shirtClimate: V4? = nil, phone: V4 = .zero, skeletal: Bool = false, regionalSkin: Bool = false, replaceEyes: Bool = false, expression: Float = 0, homeBlend: Float? = nil,
        neighborExpression: (value: Float, eyeHeight: Float)? = nil, garmentDynamics: V4 = .zero, garmentGrip: V4 = .zero,
        face: (blend: Float, strength: Float)? = nil, gait: (blend: Float, weight: Float)? = nil,
        neighborMotion: V4 = .zero, neighborPosture: V4 = .zero, photoCastPosture: V4 = .zero,
        trafficBrake: Bool? = nil, vehicle: Bool = false, rigidWorld: Bool = false, actorMotion: RegionalLocomotion.Sample? = nil
      ) {
        var material = uniforms
        if trafficBrake != nil { material.living.z = 1 }
        if residentPose {
          material.interaction = [0, 0, 0, 1]
          material.motion = [0, s.dev.stride, s.dev.gesture, s.dev.seated]
          material.phase.y = s.dev.cycle
          material.teaStudy.z = s.teaStudy.attention.value.x
        }
        if let scheduledDev {
          material.interaction = [0, 0, 0, 1]
          material.motion = [0, scheduledDev.pace, 0, 0]
          material.phase.y = scheduledDev.cycle
        }
        if let walker {
          material.interaction = [0, 0, 0, 2]
          material.motion = [0, walker.pace, 0, 0]
          material.phase.y = walker.cycle
        }
        if let actorMotion {
          material.motion.y = actorMotion.weight
          material.phase.x = actorMotion.idlePhase
          material.phase.y = actorMotion.cycle
          // Fractional mode marks a runtime-driven gait without changing the
          // existing resident (<1.5) and walker (>1.5) interaction groups.
          material.interaction.w += 0.25
          // Interaction/greeting layers and world transforms remain unchanged.
        }
        material.model = model
        if (vehicle || trafficBrake != nil) && s.regionalMovement {
          material.projectVehicle(matchMotion:reconstruction?.vehicleMotion == true)
        }
        material.garmentDynamics = garmentDynamics
        material.garmentGrip = garmentGrip
        material.neighborMotion = neighborMotion
        material.neighborPosture = neighborPosture
        material.photoCastPosture = photoCastPosture
        material.faceOverlay = gait.map { [2,$0.blend,$0.weight,0] }
          ?? face.map { [1,$0.blend,$0.strength,0] } ?? .zero
        if regionalSkin { material.faceOverlay = [0,0,cheek.x,cheek.y] }
        material.castClimate = climate
        material.phonePose = phone
        if let expression = neighborExpression { material.phonePose.z = expression.eyeHeight }
        // The regional palette already drives all actor motion. No old
        // player's arm overlays, clip offsets or per-vertex weights may
        // address the independently packed vertex/influence IDs.
        if regionalSkin {
          material.interaction = .zero
          material.motion = .zero
          material.posture = .zero
        }
        material.skeletal.x = regionalSkin ? 2 : skeletal ? 1 : 0
        material.skeletal.y = homeBlend == nil ? 0 : 1
        material.skeletal.z = homeBlend ?? 0
        material.skeletal.w = regionalSkin ? expression : (neighborExpression?.value ?? 0)
        material.phase.z = Float(animatedCount)
        material.phase.w = Float(reflectedFacades.count)
        for item in items where (item.surface.w < 1) == transparent {
          if replaceEyes && (item.refinement.z == 6 || item.refinement.z == 7) { continue }
          // Sprays use a cutout texture in the color pass. The opaque tree
          // branches and understory still contribute depth and cast shadows.
          if depthOnly, ((item.refinement.y == 6 || item.refinement.y == 9 || item.refinement.y == 10) && item.surface.z == 44)
             || item.surface.z == Float(QuarterStreetscape.Finish.coastalBough.rawValue)
             || item.surface.z == Float(QuarterStreetscape.Finish.treeLeaves.rawValue)
             || item.surface.z == Float(QuarterStreetscape.Finish.gardenSpray.rawValue)
             || item.surface.z == Float(QuarterStreetscape.Finish.gardenUnderstory.rawValue) { continue }
          if primeDepth && !(Int(exactly: item.surface.z).map(Self.isSolidFinish) ?? false) { continue }
          // Shadow and contact depth supply their own matrices. Reflections use the mirror VP.
          let indirectIndex = arguments == nil ? nil : item.indirectIndex
          if indirectIndex == nil, let bounds = item.clipBounds {
            clipTested += 1
            let outside = usePlanes
              ? (clipPlanes?.excludes(bounds) ?? false) : bounds.outside(staticMatrix)
            if outside {
              clipRejected += 1
              clipVertices += item.count
              continue
            }
          }
          let energized =
            (item.surface.z == 14 && (trafficBrake ?? s.brakeLights)) || (trafficBrake == nil && item.surface.z == 15 && s.scene.speed < -0.03)
          // Only the skinned exporter separates cloth from skin and work accessories.
          let pigment = outfit.flatMap { style in
            UInt16(exactly: item.refinement.z).flatMap { style.pigment(slot:$0) }
          }
          material.color = V4(pigment ?? (item.color * tint), energized ? 1 : 0)
          material.surface = item.surface
          material.refinement = item.refinement
          material.textile = item.textile
          if let shirtClimate {
            material.castClimate = item.surface.z == 45 && item.refinement.z == 3 ? shirtClimate : climate
          }
          if regionalSkin && item.surface.z == 38 { material.textile.w = hairPixelScale }
          enc.setVertexBuffer(item.vertices, offset: 0, index: 0)
          enc.setVertexBytes(&material, length: MemoryLayout<PlayUniform>.stride, index: 1)
          if depthOnly, let depthPipelines {
            let rigid = rigidWorld && animatedCount == 0 && item.refinement == .zero
              && Self.isRigidWorldFinish(item.surface.z)
            let rigDepth = regionalSkin && item.refinement.x == 0
              ? (pass == .sun ? rigPasses?.shadow : rigPasses?.contact) : nil
            let next = rigDepth ?? (rigid ? depthPipelines.rigid : depthPipelines.ordinary)
            if next !== currentDepth {
              enc.setRenderPipelineState(next)
              currentDepth = next
            }
          }
          if !depthOnly && !primeDepth {
            // Variants retain cutouts unless the finish is known solid.
            // Blended draws always keep their own pipeline.
            if !transparent {
              let tag = item.surface.z
              let variant = activeVariants?[tag] ?? extraVariants?[tag] ?? (regionalSkin ? cast?[tag] : nil)
              let solid = Int(exactly: tag).map(Self.isSolidFinish) ?? false
              let fallback = solid ? opaqueShading ?? localShading : localShading
              let admitted = rigidWorld && animatedCount == 0 && item.refinement == .zero
                && Self.isRigidWorldFinish(tag) && uniforms.shopFloors.z == 0
              var next = variant ?? fallback
              if regionalSkin, item.refinement.x == 0, uniforms.shopFloors.z == 0, let rigPasses {
                // The optical shell and the alternate hero keep their usual paths.
                if outside, tag == 40, item.refinement.y == 13, item.refinement.z == 1,
                   let outdoorPortrait {
                  next = outdoorPortrait
                } else if tag == 40 {
                  next = item.refinement.z == 0 ? rigPasses.variants[tag] ?? rigPasses.skin : rigPasses.skin
                } else { next = rigPasses.variants[tag] ?? next }
              }
              if admitted, let rigidColor {
                if let outdoor = exterior?[tag] {
                  next = outdoor
                } else if tag == Float(QuarterStreetscape.Finish.harbourWater.rawValue), let water = rigidColor.water {
                  next = water
                } else if let specialized = rigidColor.primary[tag] ?? rigidColor.extra?[tag] {
                  next = specialized
                } else if variant == nil && !(solid && opaqueShading != nil) {
                  next = rigidColor.ordinary
                }
              }
              if next !== currentSurface {
                enc.setRenderPipelineState(next)
                currentSurface = next
              }
            }
            enc.setFragmentBytes(&material, length: MemoryLayout<PlayUniform>.stride, index: 1)
            enc.setFragmentTexture(item.texture ?? white, index: 0)
            if let normal = item.detailNormal, let roughness = item.detailRoughness {
              enc.setFragmentTexture(normal,index:16)
              enc.setFragmentTexture(roughness,index:17)
            }
          }
          if let city = item.cityPlan {
            let report = city.encode(clipPlanes) { first,count in
              enc.drawPrimitives(type:.triangle,vertexStart:first,vertexCount:count)
            }
            if Self.traceCity { cityPasses[pass.rawValue].add(report) }
            clipTested += report.checked
            clipRejected += report.skipped
            clipVertices += report.avoidedVertices
          } else if let ib = item.indices {
            enc.drawIndexedPrimitives(
              type: .triangle, indexCount: item.count, indexType: .uint16, indexBuffer: ib,
              indexBufferOffset: item.offset)
          } else if let arguments, let indirectIndex {
            enc.drawPrimitives(type:.triangle, indirectBuffer:arguments,
                               indirectBufferOffset:indirectIndex * StaticDrawCullingPass.stride)
          } else {
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: item.count)
          }
        }
      }
      func drawRegional(_ sample: (RegionalRigActor,[simd_float4x4]),
                        model: simd_float4x4, outfit: CityHouseholds.Style? = nil, cheek: SIMD2<Float> = .zero, climate: CastClimate = CastClimate(),
                        smile: Float = 0) {
        // Cull only this pass. Keep the pose, grip and flask independent of visibility.
        if Self.clipRigDraws, uniforms.quality.z <= 0.5,
           let bounds = RegionalSkeletalMotion.drawBounds(radius:sample.0.bindRadius,
             palette:sample.1,model:model,wind:climate.wind),
           bounds.outside(clipMatrix) {
          if Self.traceCity { clipVertices += sample.0.parts.reduce(0) { n,part in
            n + part.draws.reduce(0) { $0 + $1.count }
          } }
          return
        }
        // The largest extended palette is 54 * 64 bytes (< inline Metal
        // bound). Each new indexed draw binds the matching part influence
        // buffer. Index offsets remain local to that, never to another rig.
        sample.1.withUnsafeBytes { palette in
          if let bytes = palette.baseAddress {
            enc.setVertexBytes(bytes,length:palette.count,index:9)
          }
        }
        let origin = model.columns.3
        let close = simd_distance_squared(eye,V3(origin.x,origin.y,origin.z)) < 5.5*5.5
        let optics = close ? sample.0.optics : nil
        for part in sample.0.parts {
          enc.setVertexBuffer(part.influences,offset:0,index:8)
          // Zero animatedCount switches off the legacy pose/leg/upper-body
          // sampling; all runtime motion is already in the skin palette.
          draw(part.draws,model,0,outfit:outfit,cheek:cheek,climate:climate.uniforms,shirtClimate:climate.rigUniforms,
               regionalSkin:true,replaceEyes:optics != nil,expression:smile)
        }
        if let optics {
          enc.setVertexBuffer(optics.influences,offset:0,index:8)
          draw(optics.draws,model,0,regionalSkin:true,expression:QuarterExpression.eyelid(at:s.time+sample.0.blinkPhase))
        }
        enc.setVertexBuffer(bodyLegWeights,offset:0,index:8)
        enc.setVertexBytes(&defaultPalette,length:MemoryLayout<simd_float4x4>.stride,index:9)
      }

      func drawFlask(_ recipient: Bool, _ model: simd_float4x4) {
        guard s.flaskRecipient == recipient else { return }
        if let grip = handContacts[recipient ? "resident.0" : "player"] {
          // Place the centre relative to the actual resolved finger fold.
          let p = model * V4(grip,1)
          let center = V3(p.x,p.y,p.z)
          if let swap = s.chaiExchange {
            let t = swap.weight(s.time-swap.started)
            let heading = atan2(swap.direction.x,swap.direction.y)
            let delta = V3(swap.direction.x,0,swap.direction.y)*(recipient ? Float(-0.04) : 0.04)
            let a = atan2(model.columns.2.x,model.columns.2.z)
            let rotation = a + atan2(sin(heading-a),cos(heading-a))*t
            draw(chaiFlask,translate(center+delta*t) * rotate(rotation,[0,1,0]),0)
          } else {
            draw(chaiFlask,model * translate(grip),0)
          }
        } else if !recipient && (s.scene.driving || s.transfer != nil) {
          draw(chaiFlask,modelCar * translate([-0.35,0.85,0.15]),0)
        }
      }

      enc.setVertexBuffer(poseBuffer, offset: 0, index: 2)
      enc.setVertexBytes(&inactiveFit, length: MemoryLayout<QuarterFootFit>.stride, index: 3)
      enc.setVertexBuffer(bodyLegWeights, offset: 0, index: 4)
      enc.setDepthStencilState(depthState)
      // Seed depth with the same vertex transform and indirect draws. The
      // ordinary lessEqual pass retains original ordering for coplanar ties.
      if !depthOnly, marketHistory, let foregroundDepth {
        enc.setRenderPipelineState(foregroundDepth)
        draw(regionalDraws, identity, 0, primeDepth: true)
        enc.setRenderPipelineState(localShading)
      }
      if depthOnly {
        if RegionalAtlas.rebuilt { draw(landmarkCasters, identity, 0, rigidWorld: true) }
      } else if !Self.lateHorizon {
        draw(ridgeDraws, identity, 0, rigidWorld: true)
      }
      draw(regionalDraws, identity, 0, rigidWorld: true)
      if let boat = launchDraws {
        let model = Mooring.hullTransform(s.harbourRun,weatherSeconds:s.weather.seconds,rain:rain)
        // Use this pass's projection, including the sun and cropped reflection.
        // A mooring line can still be visible when its hull is out of frame.
        func hidden(_ bounds: StaticClipBounds?, _ matrix: simd_float4x4, _ items: [PlayDraw]) -> Bool {
          guard Self.clipLaunch, let bounds, bounds.outside(matrix) else { return false }
          if Self.traceCity { clipVertices += items.reduce(0) { $0+$1.count } }
          return true
        }
        if !hidden(boat.hullBounds,staticMatrix * model,boat.hull) {
          draw(boat.hull, model, 0, rigidWorld: Self.clipLaunch && boat.hullBounds != nil)
        }
        for (end, line, bounds) in boat.lines where s.harbourRun.attached(end) {
          if !hidden(bounds,staticMatrix,line) { draw(line, identity, 0, rigidWorld: true) }
        }
        // Moving links have independent transforms from the actor's grip.
        for transform in mooringLinks { draw(boat.link,transform,0,rigidWorld:Self.clipLaunch) }
      }
      for vehicle in parkedVehicles where activeSectors.payload(vehicle.sector) != nil {
        if Self.clipParked, let bounds = vehicle.bounds, let clipPlanes, clipPlanes.excludes(bounds) {
          if Self.traceCity {
            clipVertices += vehicle.body.reduce(0) { $0+$1.count }
              + vehicle.wheelTransforms.count * vehicle.wheel.reduce(0) { $0+$1.count }
          }
          continue
        }
        draw(vehicle.body, vehicle.transform, 0)
        for transform in vehicle.wheelTransforms { draw(vehicle.wheel, transform, 0) }
      }
      // Use this pass's own projection for commuters, including mirrors and
      // sun depth. Never carry a previous camera's occlusion across a turn.
      let trafficPlanes = GPUCullPlan.FrustumPlanes(viewProjection:clipMatrix)
      func drawAvenue(_ transparent: Bool) {
        if let car = s.regionalLife.market.car {
          let model = car.transform
          let tint = V3(0.45,0.68,0.76)
          draw(body,model,0,transparent:transparent,tint:tint,trafficBrake:car.braking)
          draw(door,model,0,transparent:transparent,tint:tint,trafficBrake:car.braking)
          if !transparent {
            for z: Float in [-1.26,1.26] {
              for side: Float in [-1,1] {
                let wheel = model * translate([side*0.793,QuarterSession.tire,z]) * rotate(-car.wheel,[1,0,0])
                draw(wheels,wheel,0,vehicle:true)
              }
            }
          }
        }
        guard s.avenue.active else { return }
        for (i,car) in s.avenue.cars.enumerated()
          where s.avenue.visible(car,from:s.scene.controlledPose.position) {
          let origin = V3(car.position.x,0.036,car.position.y)
          if !trafficPlanes.intersectsSphere(center:origin+[0,0.85,0],radius:2.85) { continue }
          let model = translate(origin) * rotate(-car.heading,[0,1,0])
          let tint: V3 = s.avenue.isRegional ? CityCircuit.finish(i) :
            (i.isMultiple(of:2) ? [0.64,0.81,0.95] : [0.95,0.73,0.56])
          draw(body,model,0,transparent:transparent,tint:tint,trafficBrake:car.braking)
          draw(door,model,0,transparent:transparent,tint:tint,trafficBrake:car.braking)
          if !transparent {
            if s.avenue.isRegional && simd_distance_squared(eye,origin)<42*42 {
              let id = "commuter.\(i)"
              let driver = CityCircuit.driver(i)
              let steering = DriverSteeringPose(frontWheelAngle:car.steering)
              draw(steeringWheel,model * steering.transform,0,vehicle:true)
              if regionalRigDraws[driver]?.jointCount == 52,
                 let crew = sampleRegional(driver,id:id,.init(),steering:car.steering),
                 let pelvis = driverHips[id] {
                let seat = model * translate(DriverEntry.seat) * rotate(.pi,[0,1,0]) * translate(-pelvis)
                drawRegional(crew,model:seat,outfit:Self.commuterStyles[i])
              }
            }
            for z: Float in [-1.26,1.26] {
              for side: Float in [-1,1] {
                let wheel = model * translate([side*0.793,QuarterSession.tire,z])
                  * rotate(z < 0 ? -car.steering : 0,[0,1,0]) * rotate(-car.wheel,[1,0,0])
                draw(wheels,wheel,0,vehicle:true)
              }
            }
          }
        }
      }
      drawAvenue(false)
      drawFlask(false,modelPlayer)
      if CityPlan.bounds.contains(s.scene.controlledPose.position,margin:400) { draw(district, identity, 0, rigidWorld: true) }
      draw(nearbyFurnishings, identity, 0, rigidWorld: true)
      if KavyaBungalow.isLayout(layout) {
        let treeVP = rockDepth ?? uniforms.vp
        for tree in bungalowTreeInstances {
          let r=tree.radius, c=tree.center
          let corners = [-r,r].flatMap { x in [-r,r].flatMap { y in
            [-r,r].map { z in treeVP * V4(c+V3(x,y,z),1) }
          }}
          let outside = corners.allSatisfy { $0.x < -$0.w } || corners.allSatisfy { $0.x > $0.w } ||
            corners.allSatisfy { $0.y < -$0.w } || corners.allSatisfy { $0.y > $0.w } ||
            corners.allSatisfy { $0.z < 0 } || corners.allSatisfy { $0.z > $0.w }
          if !outside { draw(bungalowTree,tree.model,0) }
        }
        for room in BungalowDoors.Room.allCases {
          let hinge = room.hinge
          let model = translate([hinge.x, 0, hinge.y]) * rotate(s.bungalowDoors.angle(room), [0,1,0])
          draw(bungalowDoorLeaf, model, 0)
        }
        for prop in BungalowCoupleVisual.allCases where prop.isVisible(in: s.bungalowCouple) {
          if let parts = bungalowCoupleProps[prop] { draw(parts, identity, 0) }
        }
        if let surface = bungalowPhotoPlane, let photo = bungalowPhotoTexture {
          draw(bungalowPhotoBacking, identity, 0)
          draw([PlayDraw(vertices: surface, count: 6, color: [1,1,1], surface: [0.65,0,0,1],
                         texture: photo)], identity, 0)
        }
        let solo = s.bungalowSolo.progress
        func soloProp(_ prop: BungalowSoloProp, at point: SIMD3<Float>) {
          if let parts = bungalowSoloProps[prop] { draw(parts, translate(point), 0) }
        }
        soloProp(.turntable, at: BungalowSoloProp.turntablePosition)
        soloProp(.radio, at: s.bungalowSolo.radioPosition(player: s.scene.player.position, facing: s.facing))
        soloProp(.belongingsBox, at: BungalowSoloProp.keepsakeBoxPosition)
        if let keepsake = solo.displayKeepsake {
          let prop: BungalowSoloProp = switch keepsake {
          case .ticket: .ticket
          case .letter: .letter
          case .key: .key
          }
          soloProp(prop, at: BungalowSoloProp.keepsakeDisplayPosition)
        }
        soloProp(solo.lampRepaired ? .lampLit : .lampBroken, at: BungalowSoloProp.lampPosition)
        if solo.sketchSteps > 0 {
          soloProp(solo.sketchSteps == 3 ? .sketchFinished : .sketch, at: BungalowSoloProp.tablePosition)
        }
        if !solo.journal.isEmpty { soloProp(.journal, at: BungalowSoloProp.journalPosition) }
        if solo.displayJasmine { soloProp(.jasmine, at: BungalowSoloProp.jasminePosition) }
        if solo.plant != nil {
          soloProp(.plantPot, at: BungalowSoloProp.potPosition)
          if solo.plantCare > 0 {
            soloProp(solo.plantCare == 3 ? .plantMature : .plantSprout, at: BungalowSoloProp.potPosition)
          }
        }
        if s.bungalowSolo.boatSeconds > 0 {
          soloProp(.boat, at: BungalowSoloProp.boatPosition(seconds: s.bungalowSolo.boatSeconds))
        }
        let tea = s.visitTea
        func teaProp(_ piece: BungalowTeaVisual, _ model: simd_float4x4) {
          if let items = bungalowTeaProps[piece] { draw(items,model,0) }
        }
        let mintModel = translate([BungalowVisitTea.mintPosition.x,0,BungalowVisitTea.mintPosition.y])
        teaProp(.mintPot,mintModel)
        if !tea.mintCollected { teaProp(.mint,mintModel) }
        let teaKettlePosition: V3
        switch tea.stage {
        case .idle, .offered, .carrying, .served, .drunk: teaKettlePosition = [56.3,0.96,-7.06]
        case .filled: teaKettlePosition = [53.70,0.91,-7.26]
        case .brewing, .ready: teaKettlePosition = [55.15,1.0,-4.25]
        }
        teaProp(tea.stage == .filled && tea.fillSeconds > 0 ? .kettleOpen : .kettle,translate(teaKettlePosition))
        let handsFree = s.activeHomeAction == nil
        if tea.stage == .drunk, handsFree, s.homePerformance.clip == .eatFood {
          let hand = homeSample.flatMap { homePlayer?.handPosition(for:$0.sample,right:true) } ?? V3(-0.25,0.93,0.10)
          let tilt = sin(min(1,s.homePerformance.time/1.2) * .pi)
          teaProp(.cup,modelPlayer * translate(hand + V3(0,0.006,0.022)) * rotate(-0.35*tilt,[1,0,0]))
          teaProp(.tray,translate([55.55,0.96,-7.0]))
        } else if tea.stage == .carrying, handsFree {
          let hand = homeSample.flatMap { homePlayer?.handPosition(for:$0.sample,right:true) } ?? V3(-0.25,0.93,0.10)
          let tray = modelPlayer * translate(hand + V3(0,0.035,0.05))
          teaProp(.tray,tray)
          teaProp(.cup,tray * translate([-0.095,0.025,0]))
          if tea.guestID != nil { teaProp(.cup,tray * translate([0.095,0.025,0])) }
        } else if handsFree && tea.stage == .served && tea.servedSeconds < BungalowVisitTea.servedPause {
          let right = homeSample.flatMap { homePlayer?.handPosition(for:$0.sample,right:true) } ?? V3(-0.26,1.02,0.13)
          let left = homeSample.flatMap { homePlayer?.handPosition(for:$0.sample,right:false) } ?? V3(0.30,0.98,0.08)
          teaProp(.cup,modelPlayer * translate(left + V3(0,0.015,0.025)))
          if let index = tea.guestID, s.bungalowNeighbors.people.indices.contains(index) {
            let guest = s.bungalowNeighbors.people[index]
            let giver = modelPlayer * V4(right + V3(0,0.015,0.025),1)
            let recipient = BungalowNeighborMotion.receivingHand(neighbor:guest)
            // Transfer the cup at its handle, keeping the body clear of both wrists.
            let t = min(1,max(0,(s.cupReachTime - 0.70) / 0.28))
            let eased = t*t*(3-2*t)
            let grip = simd_mix(V3(giver.x,giver.y,giver.z),recipient.position,V3(repeating:eased))
            let turn = s.facing-recipient.heading
            let cupYaw = 1.5 * Float.pi - s.facing + eased*atan2(sin(turn),cos(turn))
            teaProp(.cup,translate(grip) * rotate(cupYaw,[0,1,0]) * translate([-0.070,-0.040,0]))
          }
        } else {
          teaProp(.tray,translate([55.55,0.96,-7.0]))
          teaProp(.cup,translate([55.48,0.99,-7.0]))
          if tea.guestID != nil { teaProp(.cup,translate([55.64,0.99,-7.0])) }
        }
        let home = s.bungalowActivities
        func fitting(_ piece: BungalowFitting, _ model: simd_float4x4 = identity) {
          if let items = bungalowFittings[piece] { draw(items, model, 0) }
        }
        if s.bungalowPickup.held {
          let hand = homeSample.flatMap { homePlayer?.handPosition(for:$0.sample,right:true) } ?? V3(-0.25,0.93,0.10)
          // Match the table orientation at contact and carry the notebook
          // vertically outside the right hip as the arm comes back down.
          let fraction = s.bungalowPickup.changing
            ? min(1,max(0,(s.bungalowPickup.clipTime-BungalowPickup.contact)/BungalowPickup.contact))
            : 1
          let carry = fraction*fraction*(3-2*fraction)
          let tabletop = simd_quatf(angle:.pi/2,axis:V3(0,1,0))
          let hanging = simd_quatf(angle:.pi/2,axis:V3(0,0,1))
          let turn = simd_float4x4(simd_slerp(tabletop,hanging,carry))
          let contactPalm = homePlayer.flatMap { player in
            player.sample(clip:"bookReach",time:BungalowPickup.contact).flatMap {
              player.handPosition(for:$0,right:true)
            }
          } ?? V3(-0.01,0.455,0.475)
          let tableOffset = V3(0,0.50-QuarterSession.floor(at:BungalowPickup.stance,layout:layout),
                               simd_distance(BungalowPickup.stance,BungalowPickup.book)) - contactPalm
          let offset = simd_mix(tableOffset,V3(-0.018,-0.068,0.077),V3(repeating:carry))
          fitting(.book, modelPlayer * translate(hand+offset) * turn)
        } else {
          fitting(.book, translate([BungalowPickup.book.x,0.50,BungalowPickup.book.y]))
        }
        fitting(.pan)
        if home.cooking == .heating { fitting(.heat); fitting(.rawEgg) }
        if home.cooking == .cooked && !(s.homeRoutineIsPerforming && s.activeHomeAction == .eatFood) {
          fitting(.cookedEgg)
        }
        fitting(home.bedMade ? .runner : .foldedRunner)
        if homePlayer != nil {
          var stackHeight: Float = 0
          for garment in s.hygienePlacedGarments {
            let item = s.homeAppearance.selectedItem(for:garment.layer)
            let wet = BungalowHygieneVisuals.isWet(garment.layer,itemID:item.id,wetItemIDs:s.hygiene.wetItemIDs)
            let shoes = garment.layer == .footwear
            let inner = garment.layer == .innerTop || garment.layer == .innerBottom
            let scale = max(0.01, garment.progress)
            let size = simd_float4x4(diagonal:[scale*(inner ? 0.72 : 1),scale*(inner ? 0.48 : 1),scale*(inner ? 0.69 : 1),1])
            let position = garment.position
            let height = BungalowHygieneVisuals.puddleHeight(at:position) + (shoes ? 0 : stackHeight)
            let model = translate([position.x + (shoes ? 0.23 : 0),height,position.y]) * size
            if let pieces = bungalowFittings[shoes ? .restingShoes : .garmentPile] {
              draw(pieces,model,0,tint:item.color*(wet ? 0.62 : 1))
            }
            if !shoes { stackHeight += 0.062 * size.columns.1.y }
          }
        }
        if s.homeRoutineIsPerforming {
          let props: [BungalowFitting]
          switch s.activeHomeAction {
          case .washDishes: props = [.dishPlate, .dishUtensil]
          case .eatFood: props = [.mealPlate, .mealSpoon]
          case .cookFood: props = [.spatula]
          default: props = []
          }
          let rightHand = homeSample.flatMap { homePlayer?.handPosition(for:$0.sample,right:true) }
          let leftHand = homeSample.flatMap { homePlayer?.handPosition(for:$0.sample,right:false) }
          for prop in props {
            switch (prop, leftHand, rightHand) {
            case (.dishPlate, let left?, let right?):
              fitting(.heldPlate, modelPlayer * translate(left + V3(0,-0.045,0.026)) * rotate(0.24,[1,0,0]))
              fitting(.sponge, modelPlayer * translate(right))
            case (.mealSpoon, _, let hand?):
              fitting(.handSpoon, modelPlayer * translate(hand))
            case (.spatula, _, let hand?):
              fitting(.handSpatula, modelPlayer * translate(hand))
            default:
              fitting(prop, translate(BungalowProps.offset(prop, time:s.time)))
            }
          }
        }
        let slide = home.wardrobeSlide
        fitting(.wardrobePanel, translate([45.24 - 1.47 * slide * slide * (3 - 2 * slide),0,0]))
        if home.televisionOn && !depthOnly { fitting(.screen) }
      }
      draw(wardrobeDraws, identity, 0)
      if s.physicsCrateVisible {
        let crateModel = translate(s.physicsCrate.position) * simd_float4x4(s.physicsCrate.orientation)
        draw(physicsCrate, crateModel, 0)
      }
      if windowNearby { draw(patilBlind,blindModel,0) }
      draw(roofCell, translate([16.6, 7.12, -17]), 0)
      draw(roofCell, translate([-16, 3.62, -14]), 0)
      if activeFit.enabled.x > 0 {
        enc.setVertexBytes(&activeFit, length: MemoryLayout<QuarterFootFit>.stride, index: 3)
      }
      if !hidePlayer, let homeSample {
        enc.setVertexBytes(&inactiveFit, length: MemoryLayout<QuarterFootFit>.stride, index: 3)
        enc.setVertexBuffer(homeSample.buffer, offset: homeSample.sample.firstOffset, index: 10)
        enc.setVertexBuffer(homeSample.buffer, offset: homeSample.sample.secondOffset, index: 11)
        if let homeGait {
          enc.setVertexBuffer(homeGait.buffer,offset:homeGait.sample.firstOffset,index:12)
          enc.setVertexBuffer(homeGait.buffer,offset:homeGait.sample.secondOffset,index:13)
        } else if let homeFace {
          enc.setVertexBuffer(homeFace.buffer,offset:homeFace.sample.firstOffset,index:12)
          enc.setVertexBuffer(homeFace.buffer,offset:homeFace.sample.secondOffset,index:13)
          enc.setVertexBuffer(homeFace.rest,offset:0,index:14)
        }
        for part in homeDraw {
          draw([part.item], modelPlayer, 0, tint: part.tint, climate:[0,0,part.wet ? 1 : 0,0],
               homeBlend: homeSample.sample.blend, garmentDynamics:part.garment, garmentGrip:part.grip,
               face:part.faceEligible ? homeFace.map { ($0.sample.blend,$0.strength) } : nil,
               gait:homeGait.map { ($0.sample.blend,$0.weight) })
        }
      } else if !hidePlayer, let newPlayer {
        drawRegional(newPlayer,model:modelPlayer,climate:s.kavyaClimate,smile:facialResponse(s.kavyaGreetingWeight,recipient:false))
        if let local = deliveryHandset {
          draw(phoneProp,modelPlayer*local,0,
               phone:V4(0,0,Float(s.cityClock.minute),Float(s.phoneWeatherCode)))
        }
      } else if !hidePlayer {
        var playerClimate = s.kavyaClimate.uniforms
        if let greeting = photoKavyaGreeting {
          enc.setVertexBuffer(greeting,offset:0,index:6)
          playerClimate.w = s.kavyaGreetingWeight
        }
        if let skin = photoKavyaPhone { enc.setVertexBuffer(skin,offset:0,index:7) }
        if let skeletalFrame, let influences = skeletalInfluences {
          enc.setVertexBuffer(influences, offset: 0, index: 8)
          skeletalFrame.palette.withUnsafeBytes { bytes in
            enc.setVertexBytes(bytes.baseAddress!, length: bytes.count, index: 9)
          }
        }
        draw(usePortrait ? nearActor : avatar, modelPlayer, poseCount, climate:playerClimate,
             phone:phoneData, skeletal: skeletalFrame != nil)
        if let skeletalFrame {
          if let local = KavyaSkeletalPlayer.phoneTransform(socket: skeletalFrame.phone, weight: s.phonePoseWeight) {
            draw(phoneProp, modelPlayer * local, 0,
                 phone: V4(0, 0, Float(s.cityClock.minute), Float(s.phoneWeatherCode)))
          }
        } else if let skin = phonePropSkin, photoKavyaPhone != nil, s.phonePoseWeight > 0 {
          enc.setVertexBytes(&inactiveFit, length: MemoryLayout<QuarterFootFit>.stride, index: 3)
          enc.setVertexBuffer(skin,offset:0,index:7)
          var handset = phoneData
          handset.y = 1
          draw(phoneProp,modelPlayer,0,phone:handset)
          if activeFit.enabled.x > 0 {
            enc.setVertexBytes(&activeFit, length: MemoryLayout<QuarterFootFit>.stride, index: 3)
          }
        }
        enc.setVertexBuffer(bodyLegWeights,offset:0,index:6)
        enc.setVertexBuffer(bodyLegWeights,offset:0,index:7)
        enc.setVertexBuffer(outfitPoses, offset: 0, index: 2)
        enc.setVertexBuffer(outfitLegWeights, offset: 0, index: 4)
        draw(outfit, modelPlayer, outfitCount, climate: playerClimate)
      }
      if activeFit.enabled.x > 0 {
        enc.setVertexBytes(&inactiveFit, length: MemoryLayout<QuarterFootFit>.stride, index: 3)
      }
      if s.devAtWork {
        enc.setVertexBuffer(devPoses, offset: 0, index: 2)
        let pos = s.dev.position
        let model = translate([pos.x, QuarterSession.floor(at: pos), pos.y])
          * rotate(.pi - s.dev.heading, [0, 1, 0])
        let seatFit = regionalRigDraws["dev"]?.seatOffset
        let rigModel = model * translate((seatFit ?? .zero) * s.dev.seated)
        if s.dev.seated <= 0.001 || seatFit != nil,
           let rig = sampleRegional("dev",id:"tea.dev",
             regionalWalkInput(nil,pace:s.dev.stride,cycle:s.dev.cycle,model:rigModel,
                               seat:s.dev.seated,gesture:s.dev.gesture)) {
          drawRegional(rig,model:rigModel,climate:s.actorClimate("home.dev"))
        } else {
          draw(resident, model, devCount, residentPose: true)
          enc.setVertexBuffer(apron.poses, offset: 0, index: 2)
          draw(apron.parts, model, apron.count, residentPose: true)
        }
      }
      for actor in s.householdLife.local {
        let person = actor.routine.person
        if person.usesTeaPerformance && s.devAtWork { continue }
        let pose = actor.pose, p = pose.point
        let presentation = s.actorMotion("home." + person.id)
        let model = translate([p.x, QuarterSession.floor(at: p), p.y])
          * rotate(.pi - (presentation?.heading ?? pose.heading), [0, 1, 0])
        if person.usesTeaPerformance, let rig = sampleRegional("dev",id:"home."+person.id,
          regionalWalkInput(presentation,pace:pose.speed,cycle:pose.cycle,model:model)) {
          drawRegional(rig,model:model,climate:s.actorClimate("home."+person.id))
        } else if person.usesTeaPerformance {
          enc.setVertexBuffer(devPoses, offset: 0, index: 2)
          draw(resident, model, devCount, scheduledDev: (pose.speed, pose.cycle), actorMotion: presentation)
          enc.setVertexBuffer(apron.poses, offset: 0, index: 2)
          draw(apron.parts, model, apron.count, scheduledDev: (pose.speed, pose.cycle), actorMotion: presentation)
        } else if regionalPeople.indices.contains(person.appearance.rawValue) {
          let mesh = regionalPeople[person.appearance.rawValue]
          let name = RegionalResident.roster[person.appearance.rawValue].name.lowercased()
          if let rig = sampleRegional(name,id:"home."+person.id,
              regionalWalkInput(presentation,pace:pose.speed,cycle:pose.cycle,model:model)) {
            drawRegional(rig,model:model,outfit:person.style,cheek:person.style.cheek,climate:s.actorClimate("home."+person.id))
          } else {
            enc.setVertexBuffer(mesh.poses, offset: 0, index: 2)
            draw(mesh.parts, model, mesh.count, walker: (pose.speed, pose.cycle), actorMotion: presentation)
          }
        }
      }
      for (walker, meshes) in zip(s.walkers, pedestrians) {
        let pos = walker.position
        let presentation = s.actorMotion("street." + walker.name)
        let model =
          translate([pos.x, QuarterSession.floor(at: pos), pos.y])
          * rotate(.pi - (presentation?.heading ?? walker.heading), [0, 1, 0])
        if let rig = sampleRegional(walker.name,id:"street."+walker.name,
            regionalWalkInput(presentation,pace:walker.pace,cycle:walker.cycle,model:model)) {
          drawRegional(rig,model:model,climate:s.actorClimate("street."+walker.name))
        } else {
          for mesh in meshes {
            enc.setVertexBuffer(mesh.poses, offset: 0, index: 2)
            draw(mesh.parts, model, mesh.count, walker: (walker.pace,walker.cycle), actorMotion: presentation)
          }
        }
      }
      if KavyaBungalow.isLayout(layout) {
        for neighbor in s.bungalowNeighbors.people where regionalPeople.indices.contains(neighbor.appearance) {
          let dressedMesh = neighbor.outfit == .elenaGreenDress ? elenaGreenDress : nil
          let mesh = dressedMesh
            ?? regionalPeople[neighbor.appearance]
          let p = neighbor.position
          let model = translate([p.x-0.48*neighbor.seatAmount,QuarterSession.floor(at:p, layout:layout),p.y]) * rotate(.pi-neighbor.heading,[0,1,0])
          enc.setVertexBuffer(mesh.poses,offset:0,index:2)
          if let greeting = dressedMesh == nil ? (bungalowNeighborGreeting.indices.contains(neighbor.appearance) ? bungalowNeighborGreeting[neighbor.appearance] : nil) : elenaGreenDressGreeting {
            enc.setVertexBuffer(greeting,offset:0,index:6)
          }
          draw(mesh.parts,model,mesh.count,walker:(neighbor.pace,neighbor.cycle),
               neighborExpression:(neighbor.expression.rawValue,RegionalResident.roster[neighbor.appearance].eyeHeight),
               neighborMotion:[neighbor.handReach,neighbor.cupLook,
                               RegionalResident.roster[neighbor.appearance].eyeHeight,BungalowNeighborMotion.palmHeight(neighbor)],
               neighborPosture:[neighbor.seatAmount,neighbor.gaitSpeed,1,BungalowNeighborMotion.elbowPitch(neighbor)])
          if neighbor.rainLayer > 0.02, bungalowNeighborOuterwear.indices.contains(neighbor.appearance) {
            let layer = bungalowNeighborOuterwear[neighbor.appearance]
            enc.setVertexBuffer(bungalowNeighborGreeting[neighbor.appearance],offset:0,index:6)
            let scale=0.82+0.18*neighbor.rainLayer
            let fit = translate([0,1.18,0]) * simd_float4x4(diagonal:[scale,scale,scale,1]) * translate([0,-1.18,0])
            enc.setVertexBuffer(layer.poses,offset:0,index:2)
            draw(layer.parts,model*fit,layer.count,walker:(neighbor.pace,neighbor.cycle),
                 neighborMotion:[neighbor.handReach,neighbor.cupLook,
                               RegionalResident.roster[neighbor.appearance].eyeHeight,BungalowNeighborMotion.palmHeight(neighbor)],
                 neighborPosture:[neighbor.seatAmount,neighbor.gaitSpeed,1,BungalowNeighborMotion.elbowPitch(neighbor)])
          }
          enc.setVertexBuffer(bodyLegWeights,offset:0,index:6)
        }
      }
      for actor in s.regionalLife.market.walkers where regionalPeople.indices.contains(actor.index) {
        let p = actor.pose.position
        let mesh = regionalPeople[actor.index]
        let presentation = s.actorMotion("market.\(actor.index)")
        let model = translate([p.x,QuarterSession.floor(at:p),p.y])*rotate(.pi-(presentation?.heading ?? actor.pose.heading),[0,1,0])
        if actor.index == 1 && !performer.isEmpty {
          for part in performer {
            enc.setVertexBuffer(part.poses,offset:0,index:2)
            // The optional imported performer has a separate CPU shoe-contact
            // receiver; retain its exact original linear phase and heading.
            let contactModel = translate([p.x,QuarterSession.floor(at:p),p.y])*rotate(.pi-actor.pose.heading,[0,1,0])
            draw(part.parts,contactModel,part.count,walker:(actor.pose.pace,actor.pose.cycle))
          }
          continue
        }
        let name = RegionalResident.roster[actor.index].name.lowercased()
        let gait = RegionalLocomotion.gait(for:simd_length(actor.pose.velocity))
        if let rig = sampleRegional(name,id:"market.\(actor.index)",
            regionalWalkInput(presentation,pace:actor.pose.pace,cycle:actor.pose.cycle,model:model,
                              gait:gait,turn:actor.pose.turn)) {
          drawRegional(rig,model:model,outfit:Self.marketStyles[actor.index],climate:s.actorClimate("market.\(actor.index)"))
        } else {
          enc.setVertexBuffer(mesh.poses,offset:0,index:2)
          draw(mesh.parts,model,mesh.count,walker:(actor.pose.pace,actor.pose.cycle), actorMotion: presentation)
        }
      }
      for actor in s.regionalLife.local {
        let experimental = actor.index == 0 ? photoIdris : nil
        let mesh = experimental ?? regionalPeople[actor.index]
        let (model,actorMotion,gesture,sample) = residentSample(actor)
        if let rig = sample {
          drawRegional(rig,model:model,climate:s.actorClimate("resident.\(actor.index)"),smile:actor.index == 0 ? facialResponse(gesture,recipient:true) : gesture)
          if actor.index == 0 { drawFlask(true,model) }
          continue
        }
        enc.setVertexBuffer(mesh.poses,offset:0,index:2)
        let cycle = experimental == nil ? actor.pose.cycle : actor.pose.cycle * (RegionalResident.roster[actor.index].walkCycleDistance / (1.22 * 0.86))
        var climate = experimental == nil ? V4.zero : s.idrisClimate.uniforms
        var regionalPhotoPosture = V4.zero
        if let greeting = photoIdrisGreeting, experimental != nil {
          enc.setVertexBuffer(greeting,offset:0,index:6)
          climate.w = 0
          regionalPhotoPosture = PhotoCastPosture(turn: actorMotion?.turn ?? actor.pose.turn,
            speed: simd_length(actor.pose.velocity), greeting: s.idrisGreetingWeight).uniform
        }
        draw(mesh.parts,model,mesh.count,walker:(actor.pose.pace,cycle),climate:climate,
             photoCastPosture:regionalPhotoPosture, actorMotion: actorMotion)
        enc.setVertexBuffer(bodyLegWeights,offset:0,index:6)
      }
      if !KavyaBungalow.isLayout(layout) {
        draw(body, modelCar, 0, vehicle:true)
        draw(steeringWheel, modelSteering, 0, vehicle:true)
        draw(door, modelDoor, 0, vehicle:true)
        for model in wheelModels { draw(wheels, model, 0, vehicle:true) }
      }
      // Let opaque foreground depth reject covered background fragments.
      // Keep this opt-in because equal-depth fragments depend on draw order.
      if !depthOnly && Self.lateHorizon { draw(ridgeDraws, identity, 0, rigidWorld: true) }
      outcrop?.draw(enc, uniforms: uniforms, depth: rockDepth)
      if !depthOnly {
        enc.setRenderPipelineState(localGlass)
        enc.setDepthStencilState(readDepth)
        draw(district, identity, 0, transparent: true)
        if u.shopFloors.z > 0 { draw(regionalDraws, identity, 0, transparent: true) }
        if KavyaBungalow.isLayout(layout) {
          let home = s.bungalowActivities
          if s.visitTea.stage == .filled && s.visitTea.fillSeconds > 0,
             let stream = bungalowTeaProps[.fillWater] {
            draw(stream,translate([53.70,1.31,-7.26]),0,transparent:true)
          }
          if (s.visitTea.stage == .brewing || s.visitTea.stage == .ready),
             let steam = bungalowTeaProps[.steam] {
            let drift = 0.012 * sin(s.time * 2)
            draw(steam,translate([55.15+drift,1.24,-4.25]),0,transparent:true)
          }
          func water(_ piece: BungalowFitting) {
            if let items = bungalowFittings[piece] { draw(items, identity, 0, transparent: true) }
          }
          if home.kitchenTapOn { water(.kitchenWater) }
          if home.washSeconds > 0 { water(.basinWater) }
          if home.showerOn { water(.showerWater) }
          if home.flushSeconds > 0 { water(.toiletWater) }
          if s.hygieneFluidOutput > 0, let items = bungalowFittings[.reliefWater] {
            let outputScale = sqrt(s.hygieneFluidOutput)
            let floorPoint = s.reliefLandingPosition
            let usingToilet = s.activeHomeAction == .useToilet
            let hit: V3 = usingToilet ? [57.18,0.40,6.23]
              : [floorPoint.x,BungalowHygieneVisuals.puddleHeight(at:floorPoint),floorPoint.y]
            let feet = s.scene.player.position
            let outlet: V3 = usingToilet ? [57.18,0.66,6.11]
              : [feet.x + 0.06*sin(s.facing),playerFloor + 0.59,feet.y - 0.06*cos(s.facing)]
            var stream = rotate(.pi - s.facing,[0,1,0])
            stream.columns.0 *= outputScale
            stream.columns.1 = V4(outlet-hit,0)
            stream.columns.2 *= outputScale
            stream.columns.3 = V4(hit,1)
            draw(items,stream,0,transparent:true)
          }
          func drawPuddle(_ spot: BungalowHygiene.Puddle) {
            let p = spot.position
            var model = translate([p.x,BungalowHygieneVisuals.puddleHeight(at:p),p.y])
            model.columns.0.x = spot.radiusScale
            model.columns.2.z = spot.radiusScale
            draw(hygienePuddle,model,0,transparent:true)
          }
          for spot in s.hygiene.puddles { drawPuddle(spot) }
          if let forming = s.formingHygienePuddle { drawPuddle(forming) }
        }
        if !KavyaBungalow.isLayout(layout) {
          drawAvenue(true)
          draw(body, modelCar, 0, transparent:true, vehicle:true)
          draw(door, modelDoor, 0, transparent:true, vehicle:true)
        }
      }
    }
    func encodeDepth(_ texture: any MTLTexture, kind: CityDrawPlan.Pass, pipeline: any MTLRenderPipelineState, matrix: simd_float4x4, label: String) throws {
      let pass = MTLRenderPassDescriptor()
      let args = try indirect(matrix)
      if useMetal4Scene {
        guard #available(macOS 26.0, *), profiler == nil else { throw QuarterDrawError.unavailable }
        let backend = try frame?.scenePass() ?? (sceneBackend as? SerialMetal4ScenePass) ?? SerialMetal4ScenePass(device:device)
        if frame == nil { sceneBackend = backend }
        try backend.render(depth:texture,pipeline:pipeline) { encoder in
          scene(encoder, pass:kind, depthOnly:true, uniforms:u, arguments:args, rockDepth:matrix)
        }
        metal4DepthCount += 1
        return
      }
      pass.depthAttachment.texture = texture
      pass.depthAttachment.loadAction = .clear
      pass.depthAttachment.storeAction = .store
      pass.depthAttachment.clearDepth = 1
      guard profiler?.attach(to: pass, command: command) != false,
            let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
        throw QuarterDrawError.command
      }
      encoder.label = label
      encoder.setRenderPipelineState(pipeline)
      let depthPipelines = rigidDepthPasses.map { (pipeline, pipeline === shadowPass ? $0.shadow : $0.contact) }
      scene(SceneDrawEncoder(encoder), pass:kind, depthOnly: true, uniforms: u, arguments: args, rockDepth: matrix,
            depthPipelines: depthPipelines)
      encoder.endEncoding()
    }
    // Dedicated Metal 4 targets cannot alias work on a different queue after a timeout.
    let frameShadow: any MTLTexture
    if useMetal4Scene {
      let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.depth32Float,
        width:shadow.width,height:shadow.height,mipmapped:false)
      desc.storageMode = .private
      desc.usage = [.renderTarget,.shaderRead]
      guard let target = device.makeTexture(descriptor:desc) else { throw QuarterDrawError.allocation }
      frameShadow = target
    } else { frameShadow = shadow }
    try encodeDepth(frameShadow, kind:.sun, pipeline: shadowPass, matrix: u.light, label: "Varsha sun shadow")

    var contact: (any MTLTexture)?
    if contactEnabled && detail != .constrained {
      let maximumDistance: Float = 18
      guard let configuration = ScreenSpaceContactOcclusionPass.Configuration(
        near: near, far: far, scale: [sy / aspect, sy], radius: 0.48, maximumDistance: maximumDistance
      ) else { throw QuarterDrawError.command }
      let scale = min(detail == .full ? 0.5 : 0.33, 1280 / Double(max(w, h)), sqrt(921_600 / Double(w * h)))
      let width = max(1, Int(Double(w) * scale))
      let height = max(1, Int(Double(h) * scale))
      let targets = try contactTargets(
        width: width, height: height, cached: useMetal4Scene ? nil : (upscale == nil ? nativeContactTargets : spatialContactTargets))
      if !useMetal4Scene {
        if upscale == nil { nativeContactTargets = targets } else { spatialContactTargets = targets }
      }
      try encodeDepth(targets.depth, kind:.contact, pipeline: contactDepthPass, matrix: u.vp, label: "Varsha contact depth")
      try frame?.prepare(command)
      guard contactOcclusion.encode(depth: targets.depth, output: targets.visibility,
                                    configuration: configuration, command: command, profiler: profiler)
      else { throw QuarterDrawError.command }
      contact = targets.visibility
    }
    if contact == nil { try frame?.prepare(command) }
    // Both the mirrored view and the main view use this one sky field.
    guard let lookup = reflectedSky.encode(parameters:[u.weather.x,u.sunlight.w,u.weather.w,u.quality.y],
                                            command:command) else { throw QuarterDrawError.command }
    let skyLight: any MTLTexture
    if useMetal4Scene {
      // Snapshot the queue-owned lookup before crossing queues. A timed-out
      // render may retain this frame's snapshot, never the next update.
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:lookup.pixelFormat,
        width:lookup.width,height:lookup.height,mipmapped:false)
      descriptor.storageMode = .private
      descriptor.usage = .shaderRead
      guard let copy = device.makeTexture(descriptor:descriptor),
            let blit = command.makeBlitCommandEncoder() else { throw QuarterDrawError.allocation }
      blit.copy(from:lookup,to:copy)
      blit.endEncoding()
      try submit(command)
      skyLight = copy
    } else { skyLight = lookup }
    func encodeColor(
      _ targets: Targets, _ uniforms: PlayUniform, road: (any MTLTexture)? = nil,
      contact: (any MTLTexture)? = nil, scissor: MTLScissorRect? = nil
    ) throws {
      let args = try indirect(uniforms.vp)
      if Self.lodRegion && targets.depth === main.depth { lodArguments = args }
      func drawColor(_ enc: SceneDrawEncoder) {
        enc.setRenderPipelineState(air)
        enc.setDepthStencilState(readDepth)
        var sky = uniforms
        sky.phase.z = Float(targets.hdr.width)
        sky.phase.w = Float(targets.hdr.height)
        enc.setFragmentTexture(gardenHorizon ?? white, index:0)
        enc.setFragmentBytes(&sky, length: MemoryLayout<PlayUniform>.stride, index: 1)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.setRenderPipelineState(localShading)
        enc.setFragmentTexture(frameShadow, index: 1)
        enc.setFragmentTexture(roughness, index: 2)
        enc.setFragmentTexture(complexion, index: 3)
        enc.setFragmentTexture(road ?? white, index: 4)
        enc.setFragmentTexture(contact ?? white, index: 5)
        enc.setFragmentTexture(cityMaterials[.limeRender], index: 6)
        enc.setFragmentTexture(asphaltNormal, index: 7)
        enc.setFragmentTexture(terrainNormal, index: 8)
        enc.setFragmentTexture(white, index: 9)
        enc.setFragmentTexture(outcrop?.cliffMaps?.color ?? white, index: 10)
        enc.setFragmentTexture(outcrop?.cliffMaps?.normal ?? white, index: 11)
        enc.setFragmentTexture(teaDaylight.xy, index: 12)
        enc.setFragmentTexture(teaDaylight.z, index: 13)
        enc.setFragmentTexture(apartmentRooms, index: 14)
        enc.setFragmentTexture(skyLight, index: 15)
        enc.setFragmentTexture(white,index:16)
        enc.setFragmentTexture(white,index:17)
        enc.setFragmentTexture(skinDetail ?? white,index:18)
        enc.setFragmentTexture(bedroomDetail,index:19)
        enc.setFragmentTexture(uniforms.shopFloors.z > 0 ? marketMineral : white,index:21)
        enc.setFragmentTexture(cityMaterials[.asphalt] ?? white,index:20)
        enc.setFragmentTexture(roofField ?? citySky ?? white,index:22)
        if RegionalAtlas.landscape {
          enc.setFragmentTexture(arcadeSurfaces?.paving ?? white,index:23)
          enc.setFragmentTexture(arcadeSurfaces?.pavingRelief ?? white,index:24)
          enc.setFragmentTexture(arcadeSurfaces?.plaster ?? white,index:25)
          enc.setFragmentTexture(arcadeSurfaces?.plasterRelief ?? white,index:26)
        }
        reflectedFacades.withUnsafeBytes { data in
          enc.setFragmentBytes(data.baseAddress!, length: data.count, index: 2)
        }
        let crop = Self.limitMirrorDraws ? scissor.map {
          Self.mirrorVisibility(uniforms.vp,scissor:$0,width:targets.hdr.width,height:targets.hdr.height)
        } : nil
        // Vertical projection scale is invariant under camera rotation.
        let vp = uniforms.vp.columns
        let focal = simd_length(V3(vp.0.y,vp.1.y,vp.2.y))
        let hairPixelScale = 2 / (Float(targets.hdr.height)*max(0.001,focal))
        scene(enc, pass:targets.depth === main.depth ? .color : .mirror, depthOnly: false,
              uniforms: uniforms, arguments:args, mirrorClip:crop,hairPixelScale:hairPixelScale)
        if scissor == nil && rain > 0.01 {
          var droplets = uniforms
          // A drop is always within 10.5 m of the eye in each horizontal axis.
          let nearby = rainShelters.filter { shelter in
            let b = shelter.bounds
            return eye.x >= b.x-11 && eye.z >= b.y-11 && eye.x <= b.z+11 && eye.z <= b.w+11
          }
          droplets.phase.w = Float(nearby.count)
          droplets.bedrock.w = CityPlan.bounds.contains([eye.x,eye.z]) ? 0 : QuarterSession.floor(at:[eye.x,eye.z])
          enc.setRenderPipelineState(showers)
          enc.setDepthStencilState(readDepth)
          enc.setVertexBytes(&droplets, length: MemoryLayout<PlayUniform>.stride, index: 1)
          if nearby.isEmpty {
            var unused = RainShelter(bounds:.zero,ceiling:.zero)
            enc.setVertexBytes(&unused,length:MemoryLayout<RainShelter>.stride,index:3)
          } else {
            nearby.withUnsafeBytes { bytes in enc.setVertexBytes(bytes.baseAddress!,length:bytes.count,index:3) }
          }
          enc.drawPrimitives(
            type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: Int(1200 * rain))
        }
      }
      if useMetal4Scene {
        guard #available(macOS 26.0, *), let backend = try frame?.scenePass() ?? (sceneBackend as? SerialMetal4ScenePass)
        else { throw QuarterDrawError.unavailable }
        try backend.render(color:targets.hdr,depth:targets.depth,scissor:scissor,draws:drawColor)
        if scissor == nil { metal4ColorCount += 1 } else { metal4MirrorCount += 1 }
        return
      }
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = targets.hdr
      pass.colorAttachments[0].loadAction = .clear
      pass.colorAttachments[0].storeAction = .store
      pass.depthAttachment.texture = targets.depth
      pass.depthAttachment.loadAction = .clear
      pass.depthAttachment.storeAction = reconstruction?.temporal != nil && targets.depth === main.depth ? .store : .dontCare
      pass.depthAttachment.clearDepth = 1
      guard profiler?.attach(to: pass, command: command) != false,
            let enc = command.makeRenderCommandEncoder(descriptor: pass) else {
        throw QuarterDrawError.command
      }
      enc.label = scissor == nil ? "Varsha HDR scene" : "Varsha road reflection"
      if let scissor { enc.setScissorRect(scissor) }
      drawColor(SceneDrawEncoder(enc))
      enc.endEncoding()
    }

    var road: (any MTLTexture)?
    // Only the low, wet frontage pays for a second view. This local patch
    // has a separate elevation and projection from the quay road.
    let patchY = u.shopFloors.z > 0 ? RegionalAtlas.surface([min(1222,max(1145,eye.x)),283]) : 0
    let marketPlane = u.shopFloors.z > 0 && abs(eye.x - 1184) < 64
      && abs(eye.z - 288) < 24 && eye.y > patchY + 0.08 && eye.y < patchY + 12
    let surfaceY = marketPlane ? patchY : QuarterStreetscape.roadSurfaceY
    if roadReflectionMode != .disabled, wetness > 0.01, let mirror = PlanarReflectionView(
      viewProjection: u.vp, eye: eye, pointOnPlane: [0, surfaceY, 0], normal: [0, 1, 0],
      clipOffset: 0.016
    ) {
      // At most 2,073,600 pixels and 1920 on either axis, including unusual viewport shapes.
      let scale = min(marketPlane ? 0.25 : (detail == .full ? 0.5 : (detail == .balanced ? 0.375 : 0.25)), 1920 / Double(max(w, h)), sqrt(2_073_600 / Double(w * h)))
      let captureWidth = max(1, Int(Double(w) * scale))
      let captureHeight = max(1, Int(Double(h) * scale))
      let scissor = marketPlane || roadReflectionMode == .fullFrame
        ? MTLScissorRect(x: 0, y: 0, width: captureWidth, height: captureHeight)
        : reflectionScissor(u.vp, width: captureWidth, height: captureHeight)
      if let scissor {
        let previous = upscale == nil ? nativeReflectionTargets : spatialReflectionTargets
        let capture = try targets(width: captureWidth, height: captureHeight,
                                  usage: [.renderTarget, .shaderRead], cached: useMetal4Scene ? nil : previous)
        if !useMetal4Scene {
          if upscale == nil { nativeReflectionTargets = capture } else { spatialReflectionTargets = capture }
        }
        var reflected = u
        reflected.vp = mirror.viewProjection
        reflected.inverseVP = mirror.inverseViewProjection
        reflected.eye = V4(mirror.eye, 1)
        reflected.clipPlane = mirror.clipPlane
        try encodeColor(capture, reflected, scissor: scissor)
        road = capture.hdr
        u.roadReflection = [Float(w), Float(h), surfaceY, marketPlane ? 2 : 1]
      }
    }
    if contact != nil { u.ambientContact = [Float(w), Float(h), near, far] }
    try encodeColor(main, u, road: road, contact: contact)
    if reconstruction?.metal4 == nil { try frame?.prepare(finalCommand) }
    let source: any MTLTexture
    if let reconstruction, let temporal = reconstruction.temporal {
      var motion = [HDRTemporalUpscalePass.RigidDraw]()
      if reconstruction.vehicleMotion {
        let models = [modelCar, modelDoor, modelSteering] + wheelModels
        let groups = [body, door, steeringWheel] + Array(repeating:wheels,count:wheelModels.count)
        let previous = reconstruction.previousVehicle
        if previous.count != models.count { reconstruction.reset = true }
        if !reconstruction.reset {
          let stride = MemoryLayout<QuarterVertex>.stride
          for (index,parts) in groups.enumerated() {
            for part in parts where part.surface.w >= 1 {
              guard let draw = HDRTemporalUpscalePass.RigidDraw(vertices:part.vertices,
                vertexCount:part.vertices.length/stride,stride:stride,currentModel:models[index],
                previousModel:previous[index],indices:part.indices,indexOffset:part.offset,indexCount:part.count)
              else { throw QuarterDrawError.invalidPose }
              motion.append(draw)
            }
          }
        }
        reconstruction.previousVehicle = models
      }
      guard let result = temporal.encode(source:main.hdr,depth:main.depth,viewProjection:unjittered,
        reset:reconstruction.reset,jitter:reconstruction.jitter,rigidDraws:motion,command:finalCommand)
      else { throw QuarterDrawError.command }
      source = result
    } else if let metal4 = reconstruction?.metal4 {
      // Private, uncached input. A timeout cannot expose it to the next frame.
      if !useMetal4Scene { try submit(command) }
      source = try metal4(main.hdr,frame)
      try frame?.prepare(finalCommand)
    } else if let upscale {
      guard let reconstructed = upscale.encode(source: main.hdr, command: finalCommand) else {
        throw QuarterDrawError.command
      }
      source = reconstructed
    } else {
      source = history?.resolve(main.hdr,command:finalCommand) ?? main.hdr
    }
    // Profiling retains the original pass boundaries. The adaptive detail
    // tier and output budget may reject bloom without degrading base shading.
    // Final commands use one queue; do not share scratch across foreign queues.
    let displaySource: any MTLTexture
    if profiler == nil, finalCommand.commandQueue === queue,
       (allowRegionalBloom || Self.regionalBloomForced), let postFX {
      displaySource=postFX.apply(source,detail:detail,command:finalCommand)
      usedRegionalBloom=postFX.applied
    } else { displaySource=source;usedRegionalBloom=false }
    let exposure:ToneMapPass.Exposure?
    if LivingStudy.enabled { exposure=ToneMapPass.Exposure(stops:s.avenue.exposure?.stops ?? 0) }
    else if Self.regionalLook(layout) && Self.regionalExposureEnabled {
      exposure=ToneMapPass.Exposure(stops:s.regionalExposure.stops)
    } else { exposure=nil }
    guard resolve.encode(source: displaySource, output: output, command: finalCommand, exposureOverride:exposure, profiler: profiler) else {
      throw QuarterDrawError.command
    }
    try frame?.finish(finalCommand)
    submittedFrame = frame
    return road != nil
  }
}
