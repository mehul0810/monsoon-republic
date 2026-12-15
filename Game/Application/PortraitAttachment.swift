import AegisAssets
import AegisCore
import Foundation
import CryptoKit
import Metal
import simd

/// Optional local wardrobe detail. Never search outside the explicitly supplied directory.
struct PortraitAttachment {
  let parts: [SceneMesh]
  let anchors: V4
  let textures: [UInt16: any MTLTexture]

  // Vertex order is part of the binding. A stale sidecar must never drive
  // a different export, even with the same total number of vertices.
  let grip: [SIMD8<Float>]
  static func decodeGrip(_ payload: Data, positions: [V3]) throws -> [SIMD8<Float>] {
    guard (1...4096).contains(positions.count), payload.count == 32+5*positions.count else {
      throw QuarterDrawError.resource
    }
    var bind = Data(capacity: 12*positions.count)
    for p in positions {
      for value in [p.x,p.y,p.z] {
        guard value.isFinite else { throw QuarterDrawError.resource }
        withUnsafeBytes(of:value.bitPattern.littleEndian) { bind.append(contentsOf:$0) }
      }
    }
    var hash = SHA256()
    hash.update(data:bind)
    return try decodeControls(payload,count:positions.count,meshHash:hash,channels:5)
  }

  let controls: [SIMD8<Float>]
  static func decodeControls(_ payload: Data, count: Int, meshHash: SHA256, channels: Int = 6) throws -> [SIMD8<Float>] {
    guard (5...6).contains(channels), (1...49152).contains(count), payload.count == 32+channels*count else { throw QuarterDrawError.resource }
    var hash = meshHash
    let weights = payload.dropFirst(32)
    hash.update(data: weights)
    guard payload.prefix(32).elementsEqual(hash.finalize()) else { throw QuarterDrawError.resource }
    var active = Set<Int>()
    var result = Array(repeating:SIMD8<Float>.zero,count:count)
    for (index, byte) in weights.enumerated() where byte > 0 {
      active.insert(index % channels)
      result[index/channels][index%channels] = Float(byte)/255
    }
    guard active.count == channels else { throw QuarterDrawError.resource }
    return result
  }

  static func bodyIndices(_ body: SceneMesh) -> [UInt16] {
    var result = [UInt16]()
    for start in stride(from:0,to:body.indices.count,by:3) {
      let tri = body.indices[start..<start+3]
      if tri.allSatisfy({ id in
        let p = body.vertices[Int(id)].position
        return p.y > 1.56 && p.z > 0.035 && abs(p.x) < 0.06
      }) { continue }
      result.append(contentsOf:tri)
    }
    return result
  }

  static func landmarks(_ face: SceneMesh, first: Int) throws -> V4 {
    let vertices = face.vertices
    guard face.submeshes.count == 1, face.submeshes[0].material.rawValue == 1, first >= 0, first <= 16384 - vertices.count else { throw QuarterDrawError.invalidPose }
    func closest(_ p: V3) throws -> Float {
      guard let id = vertices.indices.min(by: {
        simd_distance_squared(p,vertices[$0].position) < simd_distance_squared(p,vertices[$1].position)
      }), simd_distance(vertices[id].position,p)<0.025 else { throw QuarterDrawError.invalidPose }
      return Float(first+id)
    }
    return try [closest([-0.049,1.65,0.064]),6,closest([0.049,1.65,0.064]),closest([0,1.73,0.068])]
  }

  static func load(_ folder: URL, body: SceneMesh, face: SceneMesh, first: Int, device: any MTLDevice,
                   queue: any MTLCommandQueue) throws -> Self {
    let anchors = try landmarks(face,first:first)
    func file(_ name: String) throws -> URL {
      let url = folder.appendingPathComponent(name)
      let attributes = try FileManager.default.attributesOfItem(atPath:url.path)
      guard attributes[.type] as? FileAttributeType == .typeRegular else { throw QuarterDrawError.resource }
      return url
    }
    let countURL = try file("count.bin")
    let countData = try RawRGBA8Raster.read(from:countURL,width:1,height:1)
    let count = Int(countData[3])
    let human = countData[2] == 9
    let performance = human || countData[2] == 8
    guard countData.prefix(2).elementsEqual([77,82]), performance || countData[2] == 6, (5...16).contains(count) else {
      throw QuarterDrawError.resource
    }
    var parts = [SceneMesh]()
    var slots = Set<UInt16>()
    var total = 0, controlled = 0
    var hash = SHA256()
    for i in 0..<count {
      let url = try file("part-\(i).json")
      guard let length = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,
            (1...StaticMeshPack.maximumBytes).contains(length),
            let bytes = try readExactDistrictBytes(from:url,expected:length) else {
        throw QuarterDrawError.resource
      }
      let mesh = try StaticMeshPack.decode(bytes)
      guard mesh.submeshes.count == 1, let slot = mesh.submeshes.first?.material.rawValue,
            mesh.materials.count == 1, mesh.materials[0].baseColor == nil,
            mesh.materials[0].metallicRoughnessMap == nil, mesh.materials[0].normalMap == nil,
            mesh.vertices.allSatisfy({ simd_length_squared($0.position) < 45*45 }) else {
        throw QuarterDrawError.resource
      }
      if performance {
        hash.update(data:bytes)
        if [1,6,7,8].contains(slot) { controlled += mesh.vertices.count }
      }
      slots.insert(slot)
      total += mesh.vertices.count
      parts.append(mesh)
    }
    guard slots == (performance ? [1,2,3,6,7,8] : [1,2,3,6,7]), total <= 49152 else { throw QuarterDrawError.resource }
    var controls = [SIMD8<Float>]()
    if performance {
      guard let bytes = try readExactDistrictBytes(from:file("controls.bin"), expected:32+6*controlled)
      else { throw QuarterDrawError.resource }
      controls = try decodeControls(bytes,count:controlled,meshHash:hash)
    }
    var grip = [SIMD8<Float>]()
    if human {
      guard body.vertices.count <= 4096,
            let payload = try readExactDistrictBytes(from:file("grip.bin"),expected:32+5*body.vertices.count)
      else { throw QuarterDrawError.resource }
      grip = try decodeGrip(payload,positions:body.vertices.map { $0.position })
    }
    var budget = 128*1024*1024
    var textures = [UInt16:any MTLTexture]()
    var maps: [(UInt16,String,Int)] = [(1,"face",4096),(2,"hair",2048),(7,"lashes",1024)]
    if performance { maps += [(6,"eye",1024),(8,"mouth",512),(9,"relief",1024)] }
    for (slot,name,edge) in maps {
      guard let source = MipmappedRGBA8Source(edge:edge,maximumMipBytes:budget) else {
        throw QuarterDrawError.resource
      }
      budget -= source.mipBytes
      let bytes = try source.readBase(from:file(name+".rgba"))
      textures[slot] = try quarterTexture(edge,edge,bytes,slot != 9,device:device,queue:queue,external:source)
    }
    return Self(parts:parts,anchors:anchors,textures:textures,grip:grip,controls:controls)
  }
}
