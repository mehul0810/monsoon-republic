import AegisCore
import simd

/// East is +X, south is +Z. The 500 m city keeps its surveyed origin near the southern coast.
public enum RegionalAtlas {
  public typealias Point = SIMD2<Float>
  public static let bounds = Bounds([-3000,-3000],[3000,1000])
  public static let sectorSize: Float = 200
  public struct Sector: Hashable, Sendable {
    public let x, z: Int
    public var lower: Point { bounds.lower + Point(Float(x),Float(z))*sectorSize }
    public init(_ x: Int, _ z: Int) { self.x=x; self.z=z }
  }
  public static func nearby(_ p: Point) -> [Sector] {
    let c = (p-bounds.lower)/sectorSize
    if DenseCoast.enabled {
      let (a,b) = DenseCoast.window(Int(floor(c.x)),Int(floor(c.y)))
      return (a.z...b.z).flatMap { z in (a.x...b.x).map { Sector($0,z) } }
    }
    let x = min(29,max(0,Int(floor(c.x)))), z = min(19,max(0,Int(floor(c.y))))
    return (max(0,z-2)...min(19,z+2)).flatMap { j in
      (max(0,x-2)...min(29,x+2)).map { Sector($0,j) }
    }
  }

  public struct Stop: Sendable {
    public let name: String, point: Point
    init(_ name: String,_ p: Point) { self.name=name;point=p }
  }
  public static let stops = [
    Stop("Sagar Harbour",[2150,365]), Stop("Varsha Quarter",[0,26]),
    Stop("Western Gate",[-2100,-1140]), Stop("Sangam Rail Town",[725,-1220]),
    Stop("Kesar Pass",[1840,-2160])]
  /// Deck knots hold X, altitude, Z. Heights are relative to the existing pavement.
  public static let road: [SIMD3<Float>] = [
    [2150,2,365],[1720,3,255],[1250,4,120],[790,2,48],[410,0,26],[250,0,26],
    [-250,0,26],[-665,8,-105],[-1150,14,-325],[-1510,18,-515],[-1990,22,-690],
    [-2180,32,-890],[-2100,38,-1140],[-1960,39,-1320],[-1620,38,-1370],
    [-850,36,-1370],[-465,33,-1270],[110,28,-1160],[725,34,-1220],
    [1090,52,-1430],[1390,77,-1680],[1670,104,-1860],[1980,124,-1920],
    [2140,139,-2090],[1840,164,-2160]]
  private static let mainRiver: [Point] = [
    [190,-3000],[40,-2570],[-290,-2250],[-740,-1930],[-680,-1750],
    [-1110,-1580],[-1200,-1370],[-1450,-990],[-1610,-760],[-1730,-596],
    [-1610,-400],[-1450,-220],[-1810,-60],[-2090,180],[-1910,420],[-2050,750]]
  private static let eastFork: [Point] = [[1900,-3000],[1400,-2670],[800,-2460],[480,-2180],[225,-1970],[-170,-1830],[-680,-1750]]
  private static let westFork: [Point] = [[-1420,-3000],[-1200,-2620],[-880,-2450],[-610,-2220],[-740,-1930]]
  private static let tidalArm: [Point] = [[-1610,-400],[-2090,-245],[-2320,-20],[-2430,260],[-2050,550],[-2050,750]]

  public struct Ribbon: Sendable { public var distance, height: Float; public var center: Point }
  public static func carriageway(_ p: Point) -> Ribbon {
    var result = Ribbon(distance: .greatestFiniteMagnitude,height: 0,center:p)
    for i in 1..<road.count {
      let a=road[i-1], b=road[i]
      let start=Point(a.x,a.z), direction=Point(b.x-a.x,b.z-a.z)
      let t=simd_clamp(simd_dot(p-start,direction)/simd_length_squared(direction),0,1)
      let distance=simd_distance(p,start+t*direction)
      if distance<result.distance { result = Ribbon(distance:distance,height:a.y+t*(b.y-a.y),center:start+t*direction) }
    }
    return result
  }
  private static func channelDistance(_ p: Point,_ knots: [Point],_ radius: Float) -> Float {
    guard p.y >= knots[0].y && p.y <= knots[knots.count-1].y else { return .greatestFiniteMagnitude }
    for i in 1..<knots.count where p.y <= knots[i].y {
      let a=knots[i-1], b=knots[i], prev=knots[max(0,i-2)], next=knots[min(knots.count-1,i+1)]
      let span=b.y-a.y,t=(p.y-a.y)/span
      let m0=(b.x-prev.x)/(b.y-prev.y)*span,m1=(next.x-a.x)/(next.y-a.y)*span
      let t2=t*t,t3=t2*t
      let x=(2*t3-3*t2+1)*a.x+(t3-2*t2+t)*m0+(-2*t3+3*t2)*b.x+(t3-t2)*m1
      let slope=((6*t2-6*t)*a.x+(3*t2-4*t+1)*m0+(-6*t2+6*t)*b.x+(3*t2-2*t)*m1)/span
      return abs(p.x-x)/sqrt(1+slope*slope)-radius
    }
    return .greatestFiniteMagnitude
  }
  public static func shoreline(_ x: Float) -> Float {
    let natural: Float = 540+65*sin(x/670)+41*cos(x/319) + (rebuilt ? RegionalRelief.coast(x) : 0)
    let apron: Float = max(0,max(1810-x,x-2360))
    let wharf = max(0,max(berthLip.lower.x-x,x-berthLip.upper.x))
    return min(natural,448+apron*0.85,berthLip.upper.y+0.5+wharf*0.75)
  }
  public static func bank(_ p:Point) -> Float {
    let tide: Float = rebuilt && p.x < -1200 ? RegionalRelief.tidalWidth(p) : 0
    return min(shoreline(p.x)-p.y,
        channelDistance(p,mainRiver,54+tide),channelDistance(p,eastFork,32),
        channelDistance(p,westFork,23),channelDistance(p,tidalArm,31+tide*0.46))
  }
  public static func waterLevel(_ p: Point) -> Float {
    // Align the rapid with both the 10 m near cells and the 40 m backdrop.
    let rapid: Float = enhanced ? 12*min(1,max(0,(-p.y-2240)/40)) : 0
    return -4+max(0,-p.y-260)*0.012+rapid
  }
  private static func mix(_ a: Float,_ b: Float,_ t: Float) -> Float { a+(b-a)*min(1,max(0,t)) }
  // The poured berth deck is cut into the existing coast. Its offshore face sits
  // on a 10 m terrain edge, so the rendered mesh and walking surface agree.
  public static let berthLip = Bounds([2110,439.6],[2230,440])
  public static let berthDeck: Float = -1.15

  public static func ground(_ p: Point) -> Float {
    let edge=max(abs(p.x),abs(p.y))-250
    if edge<=0 { return 0 }
    let bank=bank(p), water=waterLevel(p)
    if bank<=0 { return water - min(8,0.3-bank*0.31) }
    let north=max(0,(-p.y-840)/2100), east=min(1,max(0,(p.x+1200)/2100))
    let ridge=abs(sin(p.x/249+p.y/401))*0.34+abs(sin(p.y/223-p.x/488))*0.31
      + abs(sin(p.x/127-p.y/185))*0.13
    let originalHills=5+max(0,-p.y)*0.027+5*sin(p.x/167)*cos(p.y/230)
      + north*95 + simd_smoothstep(0,1,(-p.y-1990)/910)*(60+east*1050)*(0.32+ridge)
    let hills = rebuilt ? RegionalRelief.relief(p,originalHills,bank:bank) : originalHills
    var hillside=hills
    if p.y < -790 && p.y > -2000 && p.x > -650 && p.x < 1200 {
      let step: Float=3.4, row=floor(hills/step), phase=hills/step-row
      hillside=mix(hills,(row+simd_smoothstep(0.76,0.99,phase))*step,
                   min(1,(bank-60)/80))
    }
    // Spread the headwater cut across a broad valley instead of carving
    // the coastal bank profile into a kilometre-high mountain face.
    let alpine = rebuilt ? simd_smoothstep(2050,2700,-p.y) : 0
    let bankWeight = mix(min(bank/90,1),simd_smoothstep(0,260,bank),alpine)
    var natural=mix(water,mix(0,hillside,edge/155),bankWeight)
    if landscape && natural > 825 {
      // Ease the tallest knife edges above the settled world. Keep the river
      // profile, the road grade and the lower approach to the pass unchanged.
      let excess = natural-825
      natural = 825 + excess*(0.48 + 0.52/(1+excess/220))
    }
    let route=carriageway(p)
    // In the river corridor the carriageway is an independent bridge deck.
    let shaped=mix(route.height-0.16,natural,(route.distance-20)/(north>0.1 ? 115 : 50))
    let original = mix(natural,shaped,(bank-5)/35)
    if p.y >= 360 && p.y <= 440 && p.x >= 2090 && p.x <= 2250 {
      let across = min(simd_smoothstep(2090,2110,p.x),1-simd_smoothstep(2230,2250,p.x))
      // The Sagar terminal has a 7.4 m shoulder. Start the descent after
      // it, keeping the actual apron mesh within the walker's grade limit.
      // The quay, off-road grades and waterline stay at their original levels.
      let terminal = simd_smoothstep(2110,2140,p.x) * (1 - simd_smoothstep(2160,2190,p.x))
      return mix(original, berthDeck, across*simd_smoothstep(360+10*terminal,400,p.y))
    }
    return original
  }
  /// Barycentric height of the exact 10 m triangles emitted by RegionalScenery.
  public static func meshGround(_ p:Point) -> Float {
    meshGround(p,sampling:ground)
  }

  /// Dense decorations can cache the lattice heights for their patch
  /// without maintaining a second copy of the triangle split rule.
  package static func meshGround(_ p:Point, sampling ground:(Point)->Float) -> Float {
    let o=Point(floor(p.x/10)*10,floor(p.y/10)*10), f=(p-o)/10
    let a=ground(o),c=ground(o+[10,10])
    if f.x<=f.y {
      let b=ground(o+[0,10]);return a+(b-a)*f.y+(c-b)*f.x
    }
    let d=ground(o+[10,0]);return a+(d-a)*f.x+(c-d)*f.y
  }
  /// Bounded paved pedestrian crossing over the Sangam siding.
  public static let sangamCrossing = Bounds([764,-1282],[770,-1274])
  public static let sangamRailZ: Float = -1278
  public static let sangamRailOffsets: [Float] = [-0.8375,0.8375]
  public static func surface(_ p: Point) -> Float {
    if CityPlan.bounds.contains(p) { return 0 }
    let r=carriageway(p)
    if r.distance<=5.5 { return r.height+0.061 }
    if r.distance<7.4 && bank(r.center)>=44 {
      let outer=r.center+(p-r.center)*(7.4/r.distance)
      return mix(r.height+0.061,meshGround(outer)+0.018,(r.distance-5.5)/1.9)
    }
    return meshGround(p)
  }
  public static func passable(_ p: Point, radius: Float) -> Bool {
    guard radius.isFinite, radius >= 0, bounds.contains(p,margin: -radius) else { return false }
    if DenseCoast.enabled && (!DenseCoast.bounds.contains(p,margin: -radius)
        || DenseCoast.blocked(p,radius:radius)) { return false }
    if CityPlan.bounds.contains(p) { return true }
    let r=carriageway(p)
    if r.distance<=5.5-radius { return true }
    if landscape && (sangamTrain?.contains(p,margin:radius) == true
                     || hitsPalm(p,radius:radius) || insideInfill(p,radius:radius) || RegionalFlyover.blocked(p,radius:radius)) { return false }
    if CoastMarket.blocked(p,radius:radius) { return false }
    if rebuilt && RegionalLandmarkPlan.blocked(p,radius:radius) { return false }
    if bank(p)<radius+1 { return false }
    if let tree=tree(cellX:Int(floor(p.x/32)),cellZ:Int(floor(p.y/32))),
       simd_distance(p,tree.center)<radius+(tree.mangrove ? 1.6 : 0.42) { return false }
    if r.distance<7+radius && abs(r.height-ground(p))>0.42 { return false }
    let dx=ground(p+[1,0])-ground(p-[1,0]), dz=ground(p+[0,1])-ground(p-[0,1])
    return dx*dx+dz*dz < 1.2
  }
}
