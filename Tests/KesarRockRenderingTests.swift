import AegisCore
import Metal
import MonsoonAssets
import MonsoonWorld
@testable import MonsoonApplication
import XCTest

final class KesarRockRenderingTests: XCTestCase {
  func testFollowCameraStopsAtTheFirstBoulderAndClearsItsTop() throws {
    let rock = try XCTUnwrap(KesarOutcrop.instances.first)
    let occluders = try KesarRockRenderer.cameraOccluders()
    let y = (rock.cameraLower.y + rock.cameraUpper.y) * 0.5
    let target = SIMD3(rock.center.x, y, rock.cameraLower.z - 2)
    let eye = SIMD3(rock.center.x, y, rock.cameraUpper.z + 2)
    let anchor = SIMD2(target.x, target.z)
    let clipped = FollowCamera.clearEye(anchor: anchor, target: target, eye: eye,
                                        blockers: [], occluders: occluders)
    XCTAssertGreaterThan(clipped.z, target.z)
    XCTAssertLessThan(clipped.z, rock.cameraLower.z)
    let above = SIMD3<Float>(0, 100, 0)
    XCTAssertEqual(FollowCamera.clearEye(anchor: anchor, target: target + above, eye: eye + above,
                                         blockers: [], occluders: occluders), eye + above)
  }

  func testSignedAssetPathStreamsBothMeshesAndDropsThemOnReturnToTown() throws {
    try XCTSkipUnless(MTLCreateSystemDefaultDevice() != nil, "Requires a Metal GPU")
    let layout = try DistrictLayout.loadRegion()
    let renderer = try QuarterPlayRenderer(layout: layout, art: DistrictDecoration.quarterArt(),
      appearance: QuarterAppearance(), occluders: .empty)
    let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 384, height: 216, mipmapped: false)
    texture.usage = .renderTarget
    let output = try XCTUnwrap(renderer.device.makeTexture(descriptor: texture))
    var session = QuarterSession(layout)
    func sample() throws -> (rocks: Int, bytes: Int) {
      let command = try XCTUnwrap(renderer.queue.makeCommandBuffer())
      _ = try renderer.encode(session, into: output, command: command)
      command.commit()
      command.waitUntilCompleted()
      XCTAssertEqual(command.status, .completed)
      let budget = renderer.regionalBudget
      return (budget.rocks, budget.rockTextureBytes)
    }
    let start = session.scene.player
    XCTAssertEqual(try sample().bytes, 0)
    let end = try XCTUnwrap(RegionalAtlas.road.last)
    session.scene.player.position = [end.x,end.z]
    let near = try sample()
    XCTAssertEqual(near.rocks, KesarOutcrop.instances.count)
    XCTAssertGreaterThan(near.bytes, 0)
    session.scene.player = start
    let distant = try sample()
    XCTAssertEqual(distant.rocks, 0)
    XCTAssertEqual(distant.bytes, 0)
    session.scene.player.position = [end.x,end.z]
    let returned = try sample()
    XCTAssertEqual(returned.rocks, near.rocks)
    XCTAssertEqual(returned.bytes, near.bytes)
  }
}
