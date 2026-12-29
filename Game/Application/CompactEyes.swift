import AegisAssets
import AegisCore
import simd

/// The reduced sclera has only 46 vertices per eye. Rotating its silhouette
/// changes the nose shadow when a pupil moves. At conversation distances use
/// a fixed corneal chart and rotate the iris coordinates in the fitted frame.
/// AEGIS supplies the moving lid margins, tear line and individual lashes.
struct CompactEyes {
  enum Surface: Float {
    case cornea = 0, lid, upperRim, tear, lash
  }
  // Vertical chart coordinate where both lids meet, measured from AEGIS.
  let closureHeight: Float
  private(set) var points: [QuarterVertex] = []
  private(set) var indices: [UInt16] = []

  // Corneal channels encode directions. Only moving vertices carry offsets,
  // and only the lids use the extra mid-blink forward displacement.
  var bindRadius: Float {
    points.reduce(Float(0)) { radius, v in
      let p = simd_length(V3(v.p.x,v.p.y,v.p.z))
      if v.tint.w == Surface.cornea.rawValue { return max(radius,p) }
      let blink = simd_length(V3(v.tint.x,v.tint.y,v.tint.z))
      return max(radius,p + blink + (v.tint.w == Surface.lid.rawValue ? abs(v.uv.z) : 0))
    }
  }

  init?(_ fit: QuarterPlayRenderer.PortraitFit) {
    guard fit.fittedLids,
          let anatomy = fit.anatomy.fittingTearLine(heightMetres:0.00030,radiusMetres:0.00046),
          let expression = FacialPerformance(expressions:[.init(tick:0,blink:1)],visemes:[],maximumKeys:1),
          let sample = expression.sample(at:0), let closed = PortraitExpression(sample:sample),
          let material = SceneMesh.Material(handle:.init(rawValue:0),linearColor:[1,1,1]),
          let rims = anatomy.lidSurface(material:material),
          let lashes = anatomy.lashSurface(material:material,upperPairs:32,lowerPairs:14)
    else { return nil }
    guard let openCenter = anatomy.lidMargins(positive:true,across:0,pose:.neutral),
          let closedCenter = anatomy.lidMargins(positive:true,across:0,pose:closed),
          openCenter.x > openCenter.y else { return nil }
    closureHeight = (closedCenter.x-openCenter.y)/(openCenter.x-openCenter.y)
    guard (0...1).contains(closureHeight) else { return nil }
    for side: Float in [-1,1] {
      let center = anatomy.eye(for:side)
      let opticalAxis = side < 0 ? fit.leftAxis : fit.rightAxis
      let width = anatomy.lidHalfWidth
      let radius = anatomy.globeRadius
      let steps = 32
      let lidSegments = 6
      let columnStride = UInt16(9 + 2*(lidSegments+1))
      // The margin, sclera and skin return share the same stations.
      for col in 0...steps {
        let a = (Float(col)/Float(steps)*2-1)*0.91
        let x = side*a*width
        guard let open = anatomy.lidMargins(positive:side>0,across:a,pose:.neutral),
              let shut = anatomy.lidMargins(positive:side>0,across:a,pose:closed) else { return nil }
        func cap(_ y: Float) -> SceneMesh.Vertex? {
          let n = V3(x,y,sqrt(max(0,radius*radius-x*x-y*y)))/radius
          return anatomy.fitEye(.init(position:center+radius*n,normal:n),iris:false)
        }
        for row in 0...8 {
          let t = Float(row)/8
          guard let v = cap(open.y + t*(open.x-open.y)) else { return nil }
          let axis = simd_normalize(v.position-center)
          // The globe is stationary. Store the measured iris direction in
          // the three channels that carry blink offsets on the moving lids.
          append(v.position,v.normal,.cornea,opticalAxis,[axis.x,axis.y,axis.z,t])
          connect(col,row,stride:columnStride,reverse:side < 0)
        }
        for upper in [false,true] {
          let h: Float = upper ? 1 : -1
          let raised = upper ? open.x : open.y
          let lowered = upper ? shut.x : shut.y
          // Six contact rings follow the fitted cornea before turning
          // behind the face. A straight chord between the two margins
          // would expose the iris through the middle of a blink.
          for row in 0...lidSegments {
            let t = Float(row)/Float(lidSegments)
            func drape(_ margin: Float) -> V3? {
              if row == lidSegments { return center + V3(x*1.32,h*0.009,-0.002-0.003*a*a) }
              let edge = h*min(0.009,0.94*sqrt(max(0,radius*radius-x*x)))
              let y = margin+(edge-margin)*t
              guard let v = cap(y) else { return nil }
              return v.position + V3(0,-h*0.00014*(1-t),0.00047)
            }
            guard let position = drape(raised), let end = drape(lowered),
                  let mid = drape((raised+lowered)*0.5) else { return nil }
            let arch = max(0,mid.z-(position.z+end.z)*0.5)
            let normal = simd_normalize(V3(0.35*side*a,h*(t-0.42),1))
            append(position,normal,.lid,end-position,[t,h,arch,0])
            connect(col,row,stride:columnStride,reverse:(side < 0) == upper)
          }
        }
      }
    }
    for (mesh,region) in [(rims,PortraitAnatomy.Region.lidMargin),(lashes,.eyelashes)] {
      guard points.count+mesh.vertices.count <= 5200 else { return nil }
      let base = UInt16(points.count)
      for v in mesh.vertices {
        guard let closedVertex = anatomy.deform(v,region:region,pose:closed) else { return nil }
        let surface: Surface = region == .eyelashes ? .lash : (v.uv.y < 0.5 ? .upperRim : .tear)
        append(v.position,v.normal,surface,closedVertex.position-v.position,[v.uv.x,v.uv.y,0,0])
      }
      indices.append(contentsOf:mesh.indices.map { $0+base })
    }
  }

  private mutating func append(_ p: V3, _ n: V3, _ layer: Surface, _ delta: V3, _ uv: V4) {
    var v = QuarterVertex(p,n,.zero,.zero)
    v.uv = uv
    v.tint = V4(delta,layer.rawValue)
    points.append(v)
  }

  private mutating func connect(_ column: Int, _ row: Int, stride: UInt16, reverse: Bool) {
    guard column>0 && row>0 else { return }
    let i = UInt16(points.count-1), j = i-stride
    indices += reverse ? [j-1,j,i,i,i-1,j-1] : [j-1,i-1,i,i,j,j-1]
  }
}
