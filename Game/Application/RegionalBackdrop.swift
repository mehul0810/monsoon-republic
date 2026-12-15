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
