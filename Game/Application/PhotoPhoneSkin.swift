import Foundation

/// Bounded idle-pose joint origins and original photo-cast arm weights.
enum PhotoPhoneSkin {
  static func read(from url: URL, vertexCount: Int, maximumVertices: Int = 4096) throws -> Data? {
    guard (1...16384).contains(maximumVertices), (1...maximumVertices).contains(vertexCount),
          let data = try readExactDistrictBytes(from:url,expected:56+vertexCount*3),
          data.prefix(4) == Data("PHN1".utf8) else { return nil }
    let valid = data.withUnsafeBytes { bytes in
      guard Int(UInt32(littleEndian:bytes.loadUnaligned(fromByteOffset:4,as:UInt32.self))) == vertexCount else {
        return false
      }
      for index in 0..<12 {
        let bits = UInt32(littleEndian:bytes.loadUnaligned(fromByteOffset:8+index*4,as:UInt32.self))
        let value = Float(bitPattern:bits)
        if !value.isFinite || abs(value) > 4 { return false }
      }
      for index in 0..<vertexCount {
        let offset = 56+index*3
        if bytes[offset+2] > bytes[offset+1] || bytes[offset+1] > bytes[offset] { return false }
      }
      return true
    }
    return valid ? data : nil
  }
}
