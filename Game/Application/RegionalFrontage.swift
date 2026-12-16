import Foundation
import MonsoonAssets
import simd

extension QuarterStreetscape {
  struct FrontageKit: Decodable {
    let version: Int
    let sourceSHA256: String
    let modules: [String: [[Int]]]

    // Bound each assembly in local millimetres before converting to game units.
    static func decode(_ data: Data) -> Self? {
      let limits: [String: (Int, SIMD3<Int>)] = [
        "balcony": (18,[2750,1100,950]), "screen": (19,[2250,270,140]), "vent": (10,[1400,330,120])
      ]
      guard data.count <= 8192, let kit = try? JSONDecoder().decode(Self.self, from:data),
            kit.version == 1, kit.sourceSHA256.utf8.count == 64,
            kit.sourceSHA256.allSatisfy({ $0.isHexDigit }), kit.modules.count == limits.count else { return nil }
      for (key,(count,extent)) in limits {
        guard let rows = kit.modules[key], rows.count == count else { return nil }
        for row in rows {
          guard row.count == 7, (0...5).contains(row[6]) else { return nil }
          guard row[2] >= 0, row[2] <= 950, 2*row[2] >= row[5] else { return nil }
          for i in 0..<3 {
            guard (-3000...3000).contains(row[i]), (1...6000).contains(row[i+3]),
                  2*abs(row[i])+row[i+3] <= 2*extent[i] else { return nil }
          }
        }
      }
      return kit
    }

    static let bundled: Self? = {
      guard let url = try? DistrictDecoration.quarterResource("frontage", extension:"json"),
            let file = try? FileHandle(forReadingFrom:url) else { return nil }
      defer { try? file.close() }
      guard let data = try? file.read(upToCount:8193) else { return nil }
      return decode(data)
    }()
  }

  mutating func frontage(_ name: String, at anchor: V3, facing: Float = 1) {
    guard let rows = FrontageKit.bundled?.modules[name] else { return }
    let palette: [(Finish,V3)] = [
      (.castConcrete,[0.61,0.52,0.36]), (.metal,[0.12,0.24,0.27]),
      (.painted,[0.52,0.097,0.026]), (.metal,[0.026,0.034,0.039]),
      (.painted,[0.019,0.29,0.35]), (.painted,[0.81,0.53,0.095])
    ]
    for row in rows {
      let position = V3(Float(row[0]),Float(row[1]),facing*Float(row[2]))/1000
      let size = V3(Float(row[3]),Float(row[4]),Float(row[5]))/1000
      let (finish, color) = palette[row[6]]
      box(anchor+position,size,finish,color)
    }
  }
}
