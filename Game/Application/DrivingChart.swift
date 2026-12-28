import AegisCore
import AppKit
import MonsoonWorld
import simd

/// Heading-up navigation on the same metre grid as the journey planner.
/// Draw in a non-flipped context so a forward car always points up.
struct DrivingChart {
  typealias Point = SIMD2<Float>
  static let size = CGSize(width:190,height:156)
  static let anchor = CGPoint(x:95,y:49)
  let pose: Pose
  let forward, right: Point
  let scale: CGFloat
  let destination: Point?
  let remaining: [Point]

  init?(_ car: Pose, speed: Float, directions: DrivingDirections) {
    guard car.position.x.isFinite, car.position.y.isFinite, car.heading.isFinite, speed.isFinite,
          RegionalAtlas.bounds.contains(car.position,margin:1) else { return nil }
    pose = car
    forward = car.forward
    right = [-forward.y,forward.x]
    // Look farther ahead on fast roads while keeping the 65 m first turn in view.
    scale = 1.19 - 0.54*CGFloat(simd_smoothstep(Float(3),Float(19),abs(speed)))
    destination = directions.destination?.point
    if directions.points.indices.contains(directions.index) {
      remaining = [car.position] + directions.points[directions.index...]
    } else {
      remaining = []
    }
  }

  func project(_ world: Point) -> CGPoint {
    let delta = world - pose.position
    return CGPoint(x:Self.anchor.x+CGFloat(simd_dot(right,delta))*scale,
                   y:Self.anchor.y+CGFloat(simd_dot(forward,delta))*scale)
  }

  func draw(in g: CGContext, buildings: [Bounds]) {
    let frame = CGRect(origin:.zero,size:Self.size).insetBy(dx:1,dy:1)
    let border = CGPath(roundedRect:frame,cornerWidth:17,cornerHeight:17,transform:nil)
    let ink = CGColor(srgbRed:0.043,green:0.081,blue:0.116,alpha:1)
    let ivory = CGColor(srgbRed:1,green:0.98,blue:0.86,alpha:1)
    let gold = CGColor(srgbRed:1,green:0.75,blue:0.29,alpha:1)
    func line(_ points: [CGPoint], _ color: CGColor, _ width: CGFloat) {
      g.addLines(between:points)
      g.setStrokeColor(color)
      g.setLineWidth(width)
      g.strokePath()
    }
    func disc(_ center: CGPoint, _ radius: CGFloat, _ color: CGColor) {
      g.setFillColor(color)
      g.fillEllipse(in:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2))
    }
    g.saveGState()
    defer { g.restoreGState() }
    g.setLineJoin(.round)
    g.setLineCap(.round)
    g.addPath(border)
    g.clip()
    g.setFillColor(red:0.09,green:0.17,blue:0.18,alpha:0.96)
    g.fill(frame)
    let car = pose.position
    let extent = Float(146/scale)
    if car.y+extent > 300 {
      let n = Int(ceil(extent/4))
      var shore = (-n...n).map { i -> CGPoint in
        let x = car.x+Float(i)*4
        return project([x,RegionalAtlas.shoreline(x)])
      }
      shore.append(project([car.x+Float(n*4),1200]))
      shore.append(project([car.x-Float(n*4),1200]))
      g.addLines(between:shore)
      g.setFillColor(red:0.055,green:0.27,blue:0.36,alpha:1)
      g.fillPath()
    }
    func block(_ bounds: Bounds) {
      guard bounds.contains(car,margin:extent) else { return }
      let a = bounds.lower, b = bounds.upper
      g.addLines(between:[project(a),project([a.x,b.y]),project(b),project([b.x,a.y])])
      g.closePath()
    }
    for b in buildings { block(b) }
    for site in RegionalAtlas.sites { block(site.bounds) }
    g.setFillColor(red:0.205,green:0.284,blue:0.298,alpha:1)
    g.fillPath()
    // Foliage comes from the fixed coastal cell table. The inset never
    // requests or regenerates a scene sector to draw outside the window.
    if !RegionalAtlas.rebuilt && car.x+extent >= 320 && car.x-extent < 2048
        && car.y+extent >= -160 && car.y-extent < 416 {
      let i = Int(floor(car.x/32)), j = Int(floor(car.y/32))
      let count = Int(ceil(extent/32))
      let grove = CGColor(srgbRed:0.16,green:0.31,blue:0.245,alpha:0.8)
      for z in (j-count)...(j+count) where (-5...12).contains(z) {
        for x in (i-count)...(i+count) where (10...63).contains(x) {
          guard let tree = RegionalAtlas.tree(cellX:x,cellZ:z), tree.eastern else { continue }
          disc(project(tree.center),scale*(tree.palm ? 3.5 : 6),grove)
        }
      }
    }
    for path in RegionalFootways.routes where path.points.count > 1 {
      line(path.points.map(project),CGColor(srgbRed:0.41,green:0.64,blue:0.58,alpha:0.83),1.4)
    }
    let roads = CGMutablePath()
    for (a,b) in RoadItinerary.streets {
      let gap = abs(simd_clamp(car,simd_min(a,b),simd_max(a,b))-car)
      guard gap.x <= extent && gap.y <= extent else { continue }
      roads.move(to:project(a))
      roads.addLine(to:project(b))
    }
    for width: CGFloat in [11,8.5] {
      g.addPath(roads)
      g.setLineWidth(width*scale)
      if width == 11 { g.setStrokeColor(ink) }
      else { g.setStrokeColor(red:0.39,green:0.49,blue:0.50,alpha:1) }
      g.strokePath()
    }
    if !remaining.isEmpty {
      let route = remaining.map(project)
      line(route,ink,6.8)
      line(route,gold,3.6)
      if let destination {
        let tip = project(destination)
        disc(tip,9,ink)
        disc(tip,7,gold)
        disc(tip,3.5,ink)
      }
    }
    // North rotates around a fixed compass. The glyph remains upright.
    let dial = CGPoint(x:23,y:Self.size.height-23)
    let north = Point(-right.y,-forward.y)
    disc(dial,15,ink)
    disc(CGPoint(x:dial.x+CGFloat(north.x)*11,y:dial.y+CGFloat(north.y)*11),2.2,gold)
    line([CGPoint(x:dial.x-3.2,y:dial.y-4),CGPoint(x:dial.x-3.2,y:dial.y+4),
          CGPoint(x:dial.x+3.2,y:dial.y-4),CGPoint(x:dial.x+3.2,y:dial.y+4)],ivory,1.65)
    let p = Self.anchor
    let arrow = [CGPoint(x:p.x,y:p.y+13),CGPoint(x:p.x+9,y:p.y-9),
                 CGPoint(x:p.x,y:p.y-5),CGPoint(x:p.x-9,y:p.y-9)]
    g.addLines(between:arrow)
    g.closePath()
    g.setLineWidth(3)
    g.setStrokeColor(ink)
    g.setFillColor(ivory)
    g.drawPath(using:.fillStroke)
    g.addPath(border)
    g.setStrokeColor(red:0.87,green:0.95,blue:0.95,alpha:0.49)
    g.setLineWidth(2)
    g.strokePath()
  }
}

@MainActor
final class DrivingInset: NSView {
  private var chart: DrivingChart?
  private var buildings: [Bounds] = []
  private var refreshAfter: CFTimeInterval = 0
  override init(frame: NSRect) {
    super.init(frame:frame)
    isHidden = true
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("Driving map, direction of travel up. Press M for the north-up map.")
  }
  required init?(coder: NSCoder) { nil }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func track(_ car: Pose, speed: Float, directions: DrivingDirections, buildings: [Bounds],
             visible: Bool, time: CFTimeInterval) {
    guard visible else { if !isHidden { isHidden = true }; return }
    guard isHidden || time >= refreshAfter else { return }
    refreshAfter = time+1.0/15
    guard let next = DrivingChart(car,speed:speed,directions:directions) else {
      isHidden = true
      return
    }
    if !isHidden, let chart, next.pose == chart.pose, next.scale == chart.scale,
       next.destination == chart.destination && next.remaining == chart.remaining { return }
    self.buildings = buildings
    chart = next
    isHidden = false
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    chart?.draw(in:context,buildings:buildings)
  }
}
