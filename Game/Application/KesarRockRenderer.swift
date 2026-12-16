import AegisAssets
import AegisCore
import AegisMetal
import Foundation
import Metal
import MonsoonAssets
import MonsoonWorld
import simd

/// The two immutable scanned meshes share their index buffers and maps across all placements.
private struct KesarRockMesh {
  let vertices, indices: any MTLBuffer
  let count: Int
  let colorRoughness, normals: any MTLTexture
  let tint: V3
  let roughness: Float

  init(_ variant: KesarOutcrop.Variant, device: any MTLDevice, queue: any MTLCommandQueue) throws {
    let name = variant == .a ? "kesar-rock-a" : "kesar-rock-b"
    let url = try DistrictDecoration.quarterResource(name, extension: "agmesh")
    let mesh = try StaticMeshPack.read(from: url)
    guard mesh.materials.count == 1, mesh.submeshes.count == 1,
          let material = mesh.materials.first, let color = material.baseColor,
          let surface = material.metallicRoughnessMap, let normal = material.normalMap,
          let factors = material.metallicRoughness, factors.metallic == 0,
          surface.width == color.width, surface.height == color.height else {
      throw QuarterDrawError.resource
    }
    let packed = try mesh.vertices.map { vertex -> QuarterVertex in
      guard let tangent = vertex.tangent else { throw QuarterDrawError.resource }
      var value = QuarterVertex(vertex.position, vertex.normal, vertex.uv, .zero)
      value.tint = tangent
      return value
    }
    guard let vb = device.makeBuffer(bytes: packed, length: packed.count * MemoryLayout<QuarterVertex>.stride),
          let ib = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count * MemoryLayout<UInt16>.stride)
    else { throw QuarterDrawError.allocation }
    vertices = vb
    indices = ib
    count = mesh.indices.count
    tint = material.linearColor
    roughness = factors.roughness
    // Both maps have the same UVs. Alpha stays linear in an sRGB Metal texture.
    var rgba = color.rgba
    for i in stride(from: 0, to: rgba.count, by: 4) { rgba[i+3] = surface.rgba[i+1] }
    colorRoughness = try quarterTexture(color.width, color.height, rgba, true, device: device, queue: queue)
    normals = try quarterTexture(normal.width, normal.height, normal.rgba, false, device: device, queue: queue)
  }
}

private struct KesarRockAssets {
  let a, b: KesarRockMesh
  let cliffColor, cliffNormal: any MTLTexture

  init(device: any MTLDevice, queue: any MTLCommandQueue) throws {
    a = try KesarRockMesh(.a, device: device, queue: queue)
    b = try KesarRockMesh(.b, device: device, queue: queue)
    cliffColor = try quarterTexture(1024, 1024, DistrictDecoration.quarterRaster("kesar-bedrock-color-roughness", size: 1024),
                                   true, device: device, queue: queue)
    cliffNormal = try quarterTexture(1024, 1024, DistrictDecoration.quarterRaster("kesar-bedrock-normal", size: 1024),
                                    false, device: device, queue: queue)
  }
}

/// A single prefetch can be in flight. The render owner joins it only if a camera
/// cut or a fast arrival reaches the active sector before decoding has finished.
private final class KesarRockLoad: Operation, @unchecked Sendable {
  private let device: any MTLDevice
  private let queue: any MTLCommandQueue
  // Written only by main(), read only after waitUntilFinished().
  private(set) var result: Result<KesarRockAssets, Error>?

  init(device: any MTLDevice, queue: any MTLCommandQueue) {
    self.device = device
    self.queue = queue
  }

  override func main() {
    result = autoreleasepool { Result { try KesarRockAssets(device: device, queue: queue) } }
  }
}

final class KesarRockRenderer {
  static func cameraOccluders() throws -> CameraOccluders {
    guard let origin = RegionalAtlas.road.last else { throw QuarterDrawError.resource }
    let volumes = try KesarOutcrop.instances.map { instance in
      guard let box = CameraOccluders.Volume(lower: instance.cameraLower-origin, upper: instance.cameraUpper-origin)
      else { throw QuarterDrawError.resource }
      return box
    }
    guard let group = CameraOccluders(volumes, origin: origin) else { throw QuarterDrawError.resource }
    return group
  }

  private struct Batch {
    let mesh: KesarRockMesh
    let transforms: any MTLBuffer
    let instances: Int
  }
  private let device: any MTLDevice
  private let transferQueue: any MTLCommandQueue
  private let colorPipeline, depthPipeline: any MTLRenderPipelineState
  private let loader = OperationQueue()
  private var load: KesarRockLoad?
  private var discardLoad = false
  private var assets: KesarRockAssets?
  private var batches: [Batch] = []

  init(device: any MTLDevice, color: any MTLRenderPipelineState, depth: any MTLRenderPipelineState) throws {
    self.device = device
    guard let queue = device.makeCommandQueue() else { throw QuarterDrawError.allocation }
    transferQueue = queue
    colorPipeline = color
    depthPipeline = depth
    loader.maxConcurrentOperationCount = 1
    loader.qualityOfService = .userInitiated
  }

  var cliffMaps: (color: any MTLTexture, normal: any MTLTexture)? {
    assets.map { ($0.cliffColor, $0.cliffNormal) }
  }

  var budget: (bytes: Int, instances: Int, textureBytes: Int) {
    let buffers = assets.map { $0.a.vertices.length + $0.a.indices.length + $0.b.vertices.length + $0.b.indices.length } ?? 0
    let textures = assets.map {
      $0.a.colorRoughness.allocatedSize + $0.a.normals.allocatedSize + $0.b.colorRoughness.allocatedSize + $0.b.normals.allocatedSize
        + $0.cliffColor.allocatedSize + $0.cliffNormal.allocatedSize
    } ?? 0
    return (buffers + batches.reduce(0) { $0 + $1.transforms.length },
            batches.reduce(0) { $0 + $1.instances }, textures)
  }

  func collectUnusedPrefetch() {
    if discardLoad && load?.isFinished == true { load = nil; discardLoad = false }
  }

  // Called when the ordinary regional sector window changes. Preload two
  // sectors beyond it; drop shared resources once the camera leaves that area.
  func prepare(anchor: SIMD2<Int>, active: Set<RegionalAtlas.Sector>) throws {
    let near = KesarOutcrop.instances.contains {
      abs($0.sector.x - anchor.x) <= 4 && abs($0.sector.z - anchor.y) <= 4
    }
    discardLoad = !near && load != nil
    guard near else {
      batches.removeAll(keepingCapacity: true)
      assets = nil
      collectUnusedPrefetch()
      return
    }
    if assets == nil && load == nil {
      let work = KesarRockLoad(device: device, queue: transferQueue)
      load = work
      loader.addOperation(work)
    }
    let placements = KesarOutcrop.instances.filter { active.contains($0.sector) }
    guard !placements.isEmpty else { batches.removeAll(keepingCapacity: true); return }
    if assets == nil, let work = load {
      work.waitUntilFinished()
      defer { load = nil }
      guard let result = work.result else { throw QuarterDrawError.resource }
      assets = try result.get()
    }
    guard let assets else { throw QuarterDrawError.resource }
    var next: [Batch] = []
    for variant in [KesarOutcrop.Variant.a, .b] {
      let transforms: [simd_float4x4] = placements.filter { $0.variant == variant }.map { instance in
        var m = simd_float4x4(instance.orientation)
        m.columns.0 *= instance.scale
        m.columns.1 *= instance.scale
        m.columns.2 *= instance.scale
        m.columns.3 = V4(instance.center.x, instance.baseY, instance.center.y, 1)
        return m
      }
      guard !transforms.isEmpty else { continue }
      guard let buffer = device.makeBuffer(bytes: transforms, length: transforms.count * MemoryLayout<simd_float4x4>.stride)
      else { throw QuarterDrawError.allocation }
      next.append(Batch(mesh: variant == .a ? assets.a : assets.b, transforms: buffer, instances: transforms.count))
    }
    batches = next
  }

  func draw(_ encoder: SceneDrawEncoder, uniforms: PlayUniform, depth: simd_float4x4?) {
    guard !batches.isEmpty else { return }
    encoder.setRenderPipelineState(depth == nil ? colorPipeline : depthPipeline)
    if var depth { encoder.setVertexBytes(&depth, length: MemoryLayout<simd_float4x4>.stride, index: 1) }
    for batch in batches {
      let mesh = batch.mesh
      encoder.setVertexBuffer(mesh.vertices, offset: 0, index: 0)
      encoder.setVertexBuffer(batch.transforms, offset: 0, index: 2)
      if depth == nil {
        var u = uniforms
        u.color = V4(mesh.tint, 1)
        u.surface = [mesh.roughness, 0, 33, 1]
        encoder.setVertexBytes(&u, length: MemoryLayout<PlayUniform>.stride, index: 1)
        encoder.setFragmentBytes(&u, length: MemoryLayout<PlayUniform>.stride, index: 1)
        encoder.setFragmentTexture(mesh.colorRoughness, index: 0)
        encoder.setFragmentTexture(mesh.normals, index: 9)
      }
      encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint16,
                                    indexBuffer: mesh.indices, indexBufferOffset: 0, instanceCount: batch.instances)
    }
  }
}
