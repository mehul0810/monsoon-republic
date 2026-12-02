import Foundation

/// A bundled, bounded array of QuarterVertex records for the shared tree LOD.
enum BungalowTreeAsset {
  static func validate(_ data: Data, limit: Int) -> Int? {
    guard limit > 0, data.count >= 12, data.prefix(8).elementsEqual("MTREE001".utf8) else { return nil }
    let count = Int(data[8]) | (Int(data[9]) << 8) | (Int(data[10]) << 16) | (Int(data[11]) << 24)
    guard count > 0, count <= limit, count % 3 == 0,
          data.count == 12 + count * MemoryLayout<QuarterVertex>.stride else { return nil }
    let finite = data.withUnsafeBytes { bytes in
      stride(from: 12, to: bytes.count, by: MemoryLayout<Float>.size).allSatisfy {
        bytes.loadUnaligned(fromByteOffset:$0,as:Float.self).isFinite
      }
    }
    return finite ? count : nil
  }

  static func read(_ url: URL, limit: Int) throws -> (Data,Int) {
    let attributes = try FileManager.default.attributesOfItem(atPath:url.path)
    guard attributes[.type] as? FileAttributeType == .typeRegular,
          let size = attributes[.size] as? NSNumber, size.int64Value >= 12,
          size.int64Value <= 12 + limit * MemoryLayout<QuarterVertex>.stride
    else { throw QuarterDrawError.resource }
    let data = try Data(contentsOf:url,options:.mappedIfSafe)
    guard data.count == size.intValue, let count = validate(data,limit:limit)
    else { throw QuarterDrawError.resource }
    return (data,count)
  }
}
