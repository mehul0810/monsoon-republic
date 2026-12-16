import AegisCore
import MonsoonWorld
import simd

extension QuarterStreetscape {
  /// A 40 m fan has a 10 m rim wherever it borders a streamed sector.
  /// Each patch shares the same raw heights and normal halo with the near grid.
  static func regionalBackdrop() -> Self {
    var kit = Self()
    let grid = RegionalTerrainGrid(origin: RegionalAtlas.bounds.lower,columns:600,rows:400,step:10)
    var land = [QuarterVertex]()
    land.reserveCapacity(380_000)
    for z in stride(from:0,to:400,by:4) {
      for x in stride(from:0,to:600,by:4) {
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
              [0,1,0],[-1,RegionalAtlas.enhanced ? RegionalAtlas.waterLevel([p.x,p.z])-p.y : 0],[0.039,0.162,0.176])
          }
          let a = sea(x,z), b = sea(x,z+4), c = sea(x+4,z+4), d = sea(x+4,z)
          land += [a,b,c,a,c,d]
        }
      }
    }
    kit.batches[.distantLand] = land
    kit.regionalLandmarks()
    kit.regionalSeafront()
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
        let p = tree.center
        let base = RegionalAtlas.meshGround(p)
        let size: Float = (tree.mangrove ? 4 : 9) + Float(tree.seed%5)*0.38
        let color = V3(0.037,0.091,0.024)*(0.78+Float(tree.seed%8)*0.064)
        func vertex(_ offset: V3, _ n: V3, _ gain: Float) -> QuarterVertex {
          return QuarterVertex(V3(p.x,base,p.y)+offset*size,n,[p.x+4000,p.y],color*gain)
        }
        let top = vertex([0,1.2,0],[0,1,0],1.34)
        func rim(_ i: Int) -> QuarterVertex {
          let theta = Float(i%5)*2*Float.pi/5+Float(tree.seed%31)*0.2
          let ray = V3(cos(theta),0,sin(theta))
          return vertex(ray*0.64+[0,0.31,0],simd_normalize(ray+[0,0.45,0]),0.54)
        }
        for j in 0..<5 { crowns += [top,rim(j+1),rim(j)] }
      }
    }
    // Each candidate cell emits at most 15 vertices.
    batches[.distantLand,default:[]] += crowns
  }
}
