import Foundation

/// Compact skin data tied to the exported photo mesh's vertex order.
enum PhotoGreetingSkin {
  static func read(from url: URL, vertexCount: Int, maximumVertices: Int = 4096) throws -> Data? {
    guard (1...16384).contains(maximumVertices), (1...maximumVertices).contains(vertexCount),
          let data = try readExactDistrictBytes(from:url, expected:40 + vertexCount * 2),
          data.prefix(4) == Data("GRT1".utf8) else { return nil }
    let valid = data.withUnsafeBytes { bytes in
      guard Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset:4, as:UInt32.self))) == vertexCount else {
        return false
      }
      for index in 0..<8 {
        let bits = UInt32(littleEndian:bytes.loadUnaligned(fromByteOffset:8+index*4,as:UInt32.self))
        let value = Float(bitPattern:bits)
        if !value.isFinite || abs(value) > 4 { return false }
      }
      for vertex in 0..<vertexCount {
        if bytes[40+vertex*2+1] > bytes[40+vertex*2] { return false }
      }
      return true
    }
    return valid ? data : nil
  }
}
