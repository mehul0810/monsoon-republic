import Dispatch
import Metal
import simd

/// Four directional sky openings at four elevations for the original
/// 500 m quarter. Project horizontal masonry caps from the *drawn* kit,
/// not pedestrian colliders, planting beds or a duplicate city layout.
/// The 512 m grid leaves a small border to fade back to the regional sky.
struct CitySky {
  static let edge = 512
  static let maximumVertices = 2_000_000
  static let maximumVisits = 2_000_000
  private(set) var heights = [UInt8](repeating:0,count:edge*edge)
  private(set) var visits = 0
  private(set) var covered = 0

  init?(_ kit: QuarterStreetscape) {
    var available = Self.maximumVertices
    let masonry: [QuarterStreetscape.Finish] = [.plaster,.limeRender,.castConcrete,.firedBrick,.cement]
    for finish in masonry {
      guard let vertices = kit.batches[finish] else { continue }
      guard vertices.count <= available, vertices.count.isMultiple(of:3) else { return nil }
      available -= vertices.count
      for j in stride(from:0,to:vertices.count,by:3) {
        let a = vertices[j]
        if a.p.y < 2.7 || a.n.y < 0.99 { continue }
        guard project(a.p,vertices[j+1].p,vertices[j+2].p) else { return nil }
      }
    }
    guard covered > 0 else { return nil }
  }

  private mutating func project(_ a: V4, _ b: V4, _ c: V4) -> Bool {
    for v in [a,b,c] {
      guard v.x.isFinite, v.y.isFinite, v.z.isFinite, abs(v.x) < 1024,
            abs(v.z) < 1024, abs(v.y) < 128 else { return false }
    }
    guard a.y == b.y, a.y == c.y else { return true }
    let x = SIMD2(a.x,a.z), y = SIMD2(b.x,b.z), z = SIMD2(c.x,c.z)
    let minCorner = simd_min(x,simd_min(y,z)), maxCorner = simd_max(x,simd_max(y,z))
    // Ignore railings, balcony lips, drain pipes and trim smaller than a cell.
    guard (maxCorner-minCorner).min() >= 1 else { return true }
    func cell(_ u: Float) -> Int { max(0,min(Self.edge,Int(ceil(u-0.5))+Self.edge/2)) }
    let columns = cell(minCorner.x)..<cell(maxCorner.x)
    let rows = cell(minCorner.y)..<cell(maxCorner.y)
    visits += columns.count*rows.count
    guard visits <= Self.maximumVisits else { return false }
    let code = UInt8(clamping:Int((a.y*8).rounded()))
    func inside(_ p: SIMD2<Float>, _ q: SIMD2<Float>, _ r: SIMD2<Float>) -> Bool {
      let u = q-p, v = r-p
      return u.x*v.y <= u.y*v.x
    }
    for row in rows {
      for col in columns {
        let p = SIMD2(Float(col-Self.edge/2)+0.5,Float(row-Self.edge/2)+0.5)
        if inside(x,y,p), inside(y,z,p), inside(z,x,p) {
          let i = row*Self.edge+col
          if heights[i] == 0 { covered += 1 }
          heights[i] = max(heights[i],code)
        }
      }
    }
    return true
  }

  /// A failed bake falls back to ordinary hemispherical lighting. Only
  /// the 4 MiB result outlives the renderer's static geometry upload.
  func bake(device: any MTLDevice, queue: any MTLCommandQueue, library: any MTLLibrary) -> (any MTLTexture)? {
    let n = Self.edge
    guard device.hasUnifiedMemory, let kernel = library.makeFunction(name:"bakeCitySky"),
          let state = try? device.makeComputePipelineState(function:kernel) else { return nil }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:n,height:n*4,mipmapped:false)
    d.storageMode = .shared
    d.usage = [.shaderWrite,.shaderRead]
    guard let field = device.makeTexture(descriptor:d),
          let source = device.makeBuffer(bytes:heights,length:heights.count,options:.storageModeShared),
          let command = queue.makeCommandBuffer(), let compute = command.makeComputeCommandEncoder() else { return nil }
    field.label = "Varsha directional sky"
    command.label = "Bake static street sky"
    compute.setComputePipelineState(state)
    compute.setBuffer(source,offset:0,index:0)
    compute.setTexture(field,index:0)
    compute.dispatchThreads(MTLSize(width:n,height:n,depth:1),threadsPerThreadgroup:MTLSize(width:8,height:8,depth:1))
    compute.endEncoding()
    let done = DispatchSemaphore(value:0)
    command.addCompletedHandler { _ in done.signal() }
    command.commit()
    guard done.wait(timeout:.now() + .seconds(3)) == .success, command.status == .completed else { return nil }
    return field
  }
}
