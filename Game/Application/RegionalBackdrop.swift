import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// A 40 m fan has a 10 m rim wherever it borders a streamed sector.
  /// Each patch shares the same raw heights and normal halo with the near grid.
  static func regionalBackdrop(terrainOnly: Bool = false) -> Self {
    var kit = Self()
    let grid = RegionalTerrainGrid(origin: RegionalAtlas.bounds.lower,columns:600,rows:400,step:10)
    var land = [QuarterVertex]()
    land.reserveCapacity(380_000)
    for z in stride(from:0,to:400,by:4) {
      for x in stride(from:0,to:600,by:4) {
        let first = land.count
        let center = grid[x+2,z+2]
        var wet = center.p.y < RegionalAtlas.waterLevel([center.p.x,center.p.z])
        func edge(_ a: Int,_ b: Int,_ dx: Int,_ dz: Int,_ rim: Bool) {
          let step = rim ? 1 : 4
          var last = grid[a,b]
          for t in stride(from:step,through:4,by:step) {
            let v = grid[a+t*dx,b+t*dz]
            land.append(center)
            land.append(last)
            land.append(v)
            wet = wet || v.p.y < RegionalAtlas.waterLevel([v.p.x,v.p.z])
            last = v
          }
        }
        edge(x,z,0,1,x%20 == 0)
        edge(x,z+4,1,0,(z+4)%20 == 0)
        edge(x+4,z+4,0,-1,(x+4)%20 == 0)
        edge(x+4,z,-1,0,z%20 == 0)
        if wet {
          func sea(_ i: Int,_ j: Int) -> QuarterVertex {
            let p = grid[i,j].p
            return QuarterVertex([p.x,RegionalAtlas.waterLevel([p.x,p.z]),p.z],
              [0,1,0],[-1,terrainOnly || RegionalAtlas.enhanced ? RegionalAtlas.waterLevel([p.x,p.z])-p.y : 0],[0.039,0.162,0.176])
          }
          let a = sea(x,z), b = sea(x,z+4), c = sea(x+4,z+4), d = sea(x+4,z)
          // The river levels out halfway across the last sloping patch.
          // Keep this crease on the near lattice instead of bridging it.
          let middle = sea(x,z+2)
          if abs(middle.p.y - (a.p.y+b.p.y)*0.5) > 0.001 {
            let opposite = sea(x+4,z+2)
            land += [a,middle,opposite,a,opposite,d,middle,b,c,middle,c,opposite]
          } else {
            land += [a,b,c,a,c,d]
          }
        }
        if terrainOnly {
          // The 40 m fans exactly tile each 200 m sector. Share a single
          // interior witness across every corner of both land and water,
          // including vertices lying exactly on the neighbouring sector.
          let cell = grid[x/20*20+10,z/20*20+10].p
          for index in first..<land.count {
            land[index].uv.z = cell.x
            land[index].uv.w = cell.z
          }
        }
      }
    }
    kit.batches[.distantLand] = land
    // Standard play uses only the same heightfield as its collision grid.
    // Landmark geometry belongs to the alternative layout's obstacle map.
    if terrainOnly { return kit }
    kit.regionalLandmarks()
    if RegionalAtlas.landscape { kit.settlementShells() }
    kit.regionalSeafront()
    if RegionalAtlas.landscape {
      kit.regionalFlyover()
      kit.pierYards()
      kit.fortGallery()
      kit.districtHillside()
      kit.riverStones()
    }
    return kit
  }
}

extension QuarterStreetscape {
  /// Visual extension only. The innermost ring uses the exact ten-metre
  /// boundary samples. Adjacent strips share all four diagonal corners.
  static func landscapeRim() -> Self {
    var kit = Self()
    var land = [QuarterVertex]()
    let folds = TerrainRelief(seed: 9817, wavelength: 1310, octaves: 3)!
    let offsets: [Float] = [0, 45, 130, 270, 490, 780, 1210, 1960, 3050]
    let corners: [SIMD2<Float>] = [[-3000,1000],[-3000,-3000],[3000,-3000],[3000,1000]]
    let outward: [SIMD2<Float>] = [[-1,0],[-1,-1],[1,-1],[1,0]]
    for edge in 0..<3 {
      let count = edge == 1 ? 600 : 400
      var last = [QuarterVertex]()
      for i in 0...count {
        let t = Float(i)/Float(count)
        let start = corners[edge]
        let end = corners[edge+1]
        let origin = start + (end-start)/Float(count)*Float(i)
        let axis = outward[edge]+(outward[edge+1]-outward[edge])*t
        func height(_ p: SIMD2<Float>) -> Float {
          let border = simd_clamp(p,RegionalAtlas.bounds.lower,RegionalAtlas.bounds.upper)
          let rim = RegionalAtlas.ground(border)
          let offset = max(abs(p.x-border.x),abs(p.y-border.y))
          let mountain = simd_smoothstep(1400,3550,-p.y)
          let ridge = 1-abs(folds.sample(p) ?? 0)*0.64
          let high = (130+mountain*765)*(0.36+0.64*ridge*ridge)
          let coast = simd_smoothstep(0,520,p.y)
          return rim + simd_smoothstep(0,1430,offset)*(high*(1-coast)-coast*12-rim)
        }
        var row = [QuarterVertex]()
        for offset in offsets {
          let p = origin+axis*offset
          let h = height(p)
          let sample = offset == 0 ? RegionalAtlas.ground : height
          let n = HeightfieldNormal.sample(west:sample(p-[10,0]),east:sample(p+[10,0]),
            north:sample(p-[0,10]),south:sample(p+[0,10]),spacing:[10,10]) ?? V3(0,1,0)
          let colour = RegionalTerrainGrid.material(at:p,height:h,normal:n).color
          row.append(QuarterVertex([p.x,h,p.y],n,[2,0],colour))
        }
        if !last.isEmpty {
          for j in 1..<row.count {
            let a = last[j-1], b = last[j], c = row[j], d = row[j-1]
            land += [a,c,b,a,d,c]
          }
        }
        last = row
      }
    }
    kit.batches[.distantLand] = land
    kit.farCrowns()
    return kit
  }
}

extension QuarterStreetscape {
  /// Mask each compact crown by its root, even where branches cross a sector.
  private mutating func farCrowns() {
    var crowns = [QuarterVertex]()
    for z in -94...31 {
      for x in -94...93 {
        guard let tree = RegionalAtlas.tree(cellX:x,cellZ:z),
              RegionalAtlas.bounds.contains(tree.center) else { continue }
        RegionalCanopy(tree).appendDistant(to: &crowns)
      }
    }
    RegionalGroundCover.distantScrub(to: &crowns)
    batches[.distantLand,default:[]] += crowns
  }
}

/// Each 4,096-triangle horizon batch is independent. Preserve the bit pattern
/// of every field, including signed zeros, packed flags and sea/land seams.
struct HorizonBatch {
  private struct Key: Hashable {
    let p, n, uv, tint: SIMD4<UInt32>
    init(_ vertex: QuarterVertex) {
      func bits(_ v: V4) -> SIMD4<UInt32> {
        [v.x.bitPattern,v.y.bitPattern,v.z.bitPattern,v.w.bitPattern]
      }
      p = bits(vertex.p)
      n = bits(vertex.n)
      uv = bits(vertex.uv)
      tint = bits(vertex.tint)
    }
  }
  static let cap = 3 * 4096
  let vertices: [QuarterVertex]
  let indices: [UInt16]

  init?(_ batch: [QuarterVertex]) {
    guard !batch.isEmpty, batch.count <= Self.cap, batch.count.isMultiple(of:3) else { return nil }
    var table = [Key:UInt16](), unique = [QuarterVertex](), order = [UInt16]()
    order.reserveCapacity(batch.count)
    for vertex in batch {
      let key = Key(vertex)
      if let index = table[key] {
        order.append(index)
      } else {
        let index = UInt16(unique.count)
        order.append(index)
        table[key] = index
        unique.append(vertex)
      }
    }
    guard (batch.count-unique.count)*MemoryLayout<QuarterVertex>.stride >
      batch.count*MemoryLayout<UInt16>.stride else { return nil }
    vertices = unique
    indices = order
  }
}
