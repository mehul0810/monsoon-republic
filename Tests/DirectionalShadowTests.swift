import AegisCore
import AegisMetal
import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest
import simd

final class DirectionalShadowTests: XCTestCase {
  func testMovingAmbulanceReceiverAcrossDepthCuts() throws {
    typealias Shadow = StreetDirectionalShadow
    typealias V = SIMD3<Float>
    let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
    let catalog = try ParkedVehicle.ambulance.load()
    let body = try ParkedVehicle.ambulance.meshes(catalog).body
    let handle = SceneMeshResourceTable.Handle(rawValue: 1)
    let table = try XCTUnwrap(SceneMeshResourceTable([.init(handle: handle, mesh: body)]))
    // StreetRenderer also draws its default street. Isolate this receiver
    // above the street so neither the road nor buildings can mask it.
    let base = V(0, 100, 0)
    let center = base + V(0, 1, 0)
    func renderer(_ shadow: Shadow?) throws -> StreetRenderer {
      try StreetRenderer(device: device, color: .bgra8Unorm_srgb,
                         directionalShadow: shadow, meshTable: table)
    }
    let control = try renderer(nil)
    let fixed = try renderer(XCTUnwrap(Shadow(center: center, radius: 10,
                                            biasMeters: 0.05, filtering: .filtered)))
    let slices = try XCTUnwrap(Shadow.DepthSlices(splitMeters: 13, farMeters: 32))
    let dual = try renderer(XCTUnwrap(Shadow(center: center, radius: 10, biasMeters: 0.05,
                                           filtering: .filtered, anchor: .cameraDepth(slices))))
    let floor = try XCTUnwrap(BoxSceneSnapshot.Box(center: base + V(0,-0.1,0), size: [18,0.2,18],
                                                  linearColor: [0.65,0.65,0.65]))
    let w = 640, h = 360
    func target(_ format: MTLPixelFormat) throws -> any MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
      d.storageMode = format == .bgra8Unorm_srgb ? .shared : .private
      d.usage = .renderTarget
      return try XCTUnwrap(device.makeTexture(descriptor: d))
    }
    let color = try target(.bgra8Unorm_srgb)
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = color
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = try target(StreetRenderer.depthFormat)
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    func draw(_ renderer: StreetRenderer, _ scene: BoxSceneSnapshot) throws -> [UInt8] {
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      guard renderer.encode(snapshot: scene, aspect: Float(w)/Float(h), pass: pass, command: command)
      else { throw NSError(domain: "DirectionalShadowTests", code: 1) }
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed)
      var bytes = [UInt8](repeating: 0, count: w*h*4)
      bytes.withUnsafeMutableBytes {
        color.getBytes($0.baseAddress!, bytesPerRow: w*4, from: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0)
      }
      return bytes
    }
    var original = Set<Int>()
    var ratios = [Double]()
    let cuts: [(Float,Float)] = [(9,-1),(17,1),(12.99,0),(13,0),(13.01,0),(9,-1)]
    for (index, cut) in cuts.enumerated() {
      if index == cuts.count - 1 {
        XCTAssertNil(Shadow.DepthSlices(splitMeters: 13, farMeters: 14))
      }
      let direction = cut.0 == 9 ? V(1,0.8,0.5) : V(0,0.5,1)
      let eye = center + simd_normalize(direction) * cut.0
      let actor = try XCTUnwrap(BoxSceneSnapshot.MeshPlacement(translation: base + V(cut.1,0,0), resource: handle))
      let empty = try XCTUnwrap(BoxSceneSnapshot(eye: eye, target: center, boxes: [floor], meshPlacements: []))
      let scene = try XCTUnwrap(BoxSceneSnapshot(eye: eye, target: center, boxes: [floor], meshPlacements: [actor]))
      let ground = try draw(control, empty), silhouette = try draw(control, scene)
      func receiver(_ renderer: StreetRenderer) throws -> Set<Int> {
        let lit = try draw(renderer, empty), cast = try draw(renderer, scene)
        var mask = Set<Int>()
        for i in stride(from: 0, to: lit.count, by: 4) {
          guard ground[i] == silhouette[i], ground[i+1] == silhouette[i+1], ground[i+2] == silhouette[i+2] else { continue }
          if Int(lit[i+1]) - Int(cast[i+1]) >= 8 { mask.insert(i) }
        }
        return mask
      }
      let a = try receiver(fixed), b = try receiver(dual)
      let overlap = a.intersection(b).count
      print("Ambulance receiver", cut.0, a.count, b.count, overlap)
      XCTAssertGreaterThanOrEqual(min(a.count,b.count), 16)
      XCTAssertGreaterThanOrEqual(2*overlap, max(a.count,b.count))
      if abs(cut.0 - 13) < 0.1 { ratios.append(Double(b.count)/Double(max(1,a.count))) }
      if index == 0 { original = b }
      if index == cuts.count - 1 { XCTAssertTrue(original == b) }
    }
    XCTAssertEqual(ratios.count, 3)
    XCTAssertLessThanOrEqual(try XCTUnwrap(ratios.max()) - XCTUnwrap(ratios.min()), 0.25)
  }
}
