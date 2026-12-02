import AegisCore
import Foundation
import simd

/// A separate, fitted rain layer using the neighbor's own bounded pose stream.
/// The source bodies contain baked-in clothes, so this layer does not hide them.
enum BungalowNeighborOuterwear {
  struct Mesh {
    let indices: [UInt16]
    let poses: Data
  }

  static func build(mesh: SceneMesh, source: Data, clearance: Float = 20) -> Mesh? {
    let count = mesh.vertices.count
    let frames = 6 * 12
    guard clearance.isFinite, (0...45).contains(clearance),
          (1...SceneMesh.vertexLimit).contains(count),
          source.count == 16 + count * frames * 12,
          source.prefix(4).elementsEqual("KVP1".utf8),
          source.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset:4,as:UInt32.self) }) == count,
          source.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset:8,as:UInt32.self) }) == 6,
          source.withUnsafeBytes({ $0.loadUnaligned(fromByteOffset:12,as:UInt32.self) }) == 12,
          let body = mesh.submeshes.first, body.indexRange.upperBound <= mesh.indices.count else { return nil }
    var indices = [UInt16]()
    var used = [Bool](repeating:false,count:count)
    for start in stride(from:body.indexRange.lowerBound,to:body.indexRange.upperBound,by:3) {
      let triangle = Array(mesh.indices[start..<(start+3)])
      guard triangle.allSatisfy({ Int($0) < count }) else { return nil }
      let fits = triangle.allSatisfy { index in
        let p = mesh.vertices[Int(index)].position
        return p.y >= 0.93 && p.y <= 1.46 && abs(p.x) <= 0.32
      }
      if fits {
        indices.append(contentsOf:triangle)
        for index in triangle { used[Int(index)] = true }
      }
    }
    guard !indices.isEmpty, indices.count <= 3_000 else { return nil }
    var bytes = Data(source.dropFirst(16))
    bytes.withUnsafeMutableBytes { raw in
      for frame in 0..<frames {
        for index in 0..<count where used[index] {
          let base=(frame*count+index)*12
          for axis in 0..<3 {
            let pos=Int(raw.loadUnaligned(fromByteOffset:base+axis*2,as:Int16.self))
            let normal=Int(raw.loadUnaligned(fromByteOffset:base+6+axis*2,as:Int16.self))
            let offset=Int((Float(normal)/32767 * clearance).rounded())
            let value=Int16(clamping:pos+offset)
            raw.storeBytes(of:value,toByteOffset:base+axis*2,as:Int16.self)
          }
        }
      }
    }
    return Mesh(indices:indices,poses:bytes)
  }
}
