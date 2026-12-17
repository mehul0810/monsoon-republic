import AegisCore
import AppKit
import MonsoonWorld
import simd

/// North is negative world Z and the top of the flipped drawing surface.
@MainActor
final class TravelMapCanvas: NSView {
  let origin: SIMD2<Float>
  let buildings: [Bounds]
  private let coastLocations: [TravelDestination]?
  var isDenseCoast: Bool { coastLocations != nil }
  var marketView = false
  var locations: [TravelDestination] {
    if let coastLocations {
      return marketView ? coastLocations.filter { DenseCoast.neighborhood.contains($0.point) } : coastLocations
    }
    return scale == .region ? TravelDestination.region : TravelDestination.city
  }
  var scale = TravelMapScale.region
  var destination: TravelDestination?
  var route: [SIMD2<Float>] = [] {
    didSet {
      let low = route.reduce(origin, simd_min), high = route.reduce(origin, simd_max)
      let center = (low + high) / 2
      let size = simd_max((high - low) * 1.55, SIMD2<Float>(80,68))
      routeBounds = Bounds(center - size / 2, center + size / 2)
    }
  }
  private var routeBounds = RegionalAtlas.bounds
  /// Show the complete atlas even while local walking directions are selected.
  var regionalOverview = false { didSet { needsDisplay = true } }
  var onSelect: ((TravelDestination) -> Void)?
  override var isFlipped: Bool { true }
  init(origin: SIMD2<Float>, buildings: [Bounds], coastLocations: [TravelDestination]? = nil) {
    self.origin = origin
    self.buildings = buildings
    self.coastLocations = coastLocations
    super.init(frame: .zero)
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("Travel map, north up")
  }
  required init?(coder: NSCoder) { nil }
  private var localRegion: Bool {
    scale == .region && !regionalOverview && route.count >= 2
  }

  private var extent: Bounds {
    guard scale == .region else { return CityPlan.bounds }
    if marketView { return DenseCoast.neighborhood }
    guard localRegion else { return isDenseCoast ? DenseCoast.bounds : RegionalAtlas.bounds }
    // Expand the shorter axis to use the panel while keeping map metres square.
    let area = bounds.insetBy(dx:18,dy:16)
    guard area.width > 0, area.height > 0 else { return isDenseCoast ? DenseCoast.bounds : routeBounds }
    let aspect = Float(area.width/area.height)
    let minimum = routeBounds.upper-routeBounds.lower
    let height = max(minimum.y,minimum.x/aspect)
    let half = SIMD2<Float>(height*aspect,height)/2
    let center = (routeBounds.lower+routeBounds.upper)/2
    if isDenseCoast {
      return Bounds(simd_max(center-half, DenseCoast.bounds.lower), simd_min(center+half, DenseCoast.bounds.upper))
    }
    return Bounds(center-half,center+half)
  }
  private var mapRect: CGRect {
    let area = bounds.insetBy(dx: 18, dy: 16)
    let size = extent.upper - extent.lower
    let unit = min(area.width / CGFloat(size.x), area.height / CGFloat(size.y))
    let w = CGFloat(size.x) * unit, h = CGFloat(size.y) * unit
    return CGRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h)
  }
  private func point(_ world: SIMD2<Float>) -> NSPoint {
    let uv = (world - extent.lower) / (extent.upper - extent.lower)
    let box = mapRect
    return NSPoint(x: box.minX + box.width * CGFloat(uv.x), y: box.minY + box.height * CGFloat(uv.y))
  }

  private func line(_ points: [SIMD2<Float>], color: NSColor, width: CGFloat) {
    guard let first = points.first else { return }
    let path = NSBezierPath()
    path.move(to: point(first))
    for p in points.dropFirst() { path.line(to: point(p)) }
    color.setStroke()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
  }

  private func mark(_ world: SIMD2<Float>, radius: CGFloat, color: NSColor) {
    let p = point(world)
    color.setFill()
    NSBezierPath(ovalIn: NSRect(x: p.x-radius, y: p.y-radius, width: 2*radius, height: 2*radius)).fill()
  }

  private func label(_ name: String, at position: NSPoint, size: CGFloat, centered: Bool = false) {
    let text = name as NSString
    let style: [NSAttributedString.Key:Any] = [
      .font:NSFont.systemFont(ofSize:size,weight:.medium), .foregroundColor:NSColor.white,
      .backgroundColor:NSColor.black.withAlphaComponent(0.72)]
    let width = text.size(withAttributes:style).width
    let x = max(mapRect.minX, min(position.x - (centered ? width/2 : 0), mapRect.maxX-width))
    text.draw(at:NSPoint(x:x,y:position.y),withAttributes:style)
  }

  // Terrain colour is built once at atlas resolution. Mouse selection only redraws the overlay.
  private static let terrain = makeTerrain(in:RegionalAtlas.bounds, width:360, height:240)
  private static let coastTerrain = makeTerrain(in:DenseCoast.bounds, width:240, height:240)
  private static func makeTerrain(in region: Bounds, width w: Int, height h: Int) -> NSImage? {
    let step = (region.upper - region.lower) / SIMD2<Float>(Float(w), Float(h))
    var bytes = [UInt8](repeating: 255, count: w*h*4)
    for y in 0..<h {
      for x in 0..<w {
        let p = region.lower + SIMD2(Float(x)+0.5,Float(y)+0.5) * step
        let k = 4*(y*w+x)
        let rgb: SIMD3<Float>
        if RegionalAtlas.bank(p) < 0 { rgb = [52, 102, 113] }
        else if CityPlan.bounds.contains(p) { rgb = [177, 160, 126] }
        else {
          let altitude = max(0, RegionalAtlas.ground(p))
          let band = min(1, floor(altitude / 32) / 18)
          rgb = SIMD3<Float>(111,137,113) + SIMD3<Float>(92,56,44)*band
        }
        bytes[k] = UInt8(rgb.x); bytes[k+1] = UInt8(rgb.y); bytes[k+2] = UInt8(rgb.z)
      }
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
          let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    return NSImage(cgImage: image, size: NSSize(width:w,height:h))
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    let box = mapRect
    guard box.width > 0 else { return }
    NSColor(calibratedRed:0.10,green:0.15,blue:0.16,alpha:1).setFill()
    bounds.fill()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: box).addClip()
    let road = NSColor(calibratedRed:0.92,green:0.84,blue:0.66,alpha:1)
    let stops = locations
    if scale == .region {
      if marketView {
        NSColor(calibratedRed:0.46,green:0.53,blue:0.41,alpha:1).setFill()
        box.fill()
        let visible = extent
        NSColor(calibratedRed:0.75,green:0.65,blue:0.52,alpha:1).setFill()
        for b in buildings where b.lower.x < visible.upper.x && b.lower.y < visible.upper.y
            && b.upper.x > visible.lower.x && b.upper.y > visible.lower.y {
          let a = point(b.lower), e = point(b.upper)
          NSRect(x:a.x,y:a.y,width:e.x-a.x,height:e.y-a.y).fill()
        }
      } else if localRegion {
        NSColor(calibratedRed:0.40,green:0.49,blue:0.39,alpha:1).setFill()
        box.fill()
      } else {
        let terrain = isDenseCoast ? Self.coastTerrain : Self.terrain
        terrain?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        if isDenseCoast {
          let a = point(DenseCoast.neighborhood.lower), b = point(DenseCoast.neighborhood.upper)
          NSColor.white.withAlphaComponent(0.8).setStroke()
          NSBezierPath(rect:NSRect(x:a.x,y:a.y,width:b.x-a.x,height:b.y-a.y)).stroke()
        }
      }
      let pixelsPerMetre = box.width / CGFloat(extent.upper.x - extent.lower.x)
      line(RegionalAtlas.road.map { [$0.x,$0.z] }, color: road,
           width: localRegion ? max(2.4, pixelsPerMetre * 11) : 2.4)
      if isDenseCoast {
        let width = max(1, pixelsPerMetre * 8)
        for x in DenseCoast.lanes {
          line([[x,x == 1106 ? 98 : 297],[x,369]],color:road,width:width)
        }
        for z: Float in [297,369] {
          line([[1106,z],[1293,z]],color:road,width:width)
        }
      }
      for footway in RegionalFootways.routes {
        line(footway.points, color: .white.withAlphaComponent(0.85),
             width: localRegion ? max(1, pixelsPerMetre * 1.6) : 1)
      }
      if localRegion {
        let sidingZ = RegionalAtlas.sangamRailZ
        line([[280,sidingZ],[1190,sidingZ]], color:.darkGray, width: max(1, pixelsPerMetre * 1.8))
        for site in RegionalAtlas.sites {
          let visible = extent
          guard site.bounds.lower.x < visible.upper.x && site.bounds.upper.x > visible.lower.x
            && site.bounds.lower.y < visible.upper.y && site.bounds.upper.y > visible.lower.y else { continue }
          let a = point(site.bounds.lower), b = point(site.bounds.upper)
          let colour = site.kind == .shop
            ? NSColor(calibratedRed:0.80,green:0.54,blue:0.36,alpha:1)
            : NSColor(calibratedRed:0.68,green:0.65,blue:0.55,alpha:1)
          colour.setFill()
          NSRect(x:a.x,y:a.y,width:b.x-a.x,height:b.y-a.y).fill()
        }
      }
    } else {
      NSColor(calibratedRed:0.32,green:0.40,blue:0.35,alpha:1).setFill()
      box.fill()
      let px = box.width / 500
      for x in CityPlan.ringRoads + [0] {
        line([[x,-250],[x,250]], color: road, width: max(1,px*CGFloat(x == 0 ? 14 : 8)))
      }
      for z in CityPlan.ringRoads { line([[-250,z],[250,z]], color: road, width:max(1,px*7)) }
      for z in CityPlan.crossings {
        line([[-250,z],[-9.46,z]],color:road,width:max(1,px*6.4))
        line([[9.46,z],[250,z]],color:road,width:max(1,px*6.4))
      }
      for x: Float in [-65,65] {
        line([[x,-250],[x,250]],color:road,width:max(1,px*6.2))
      }
      for b in buildings where CityPlan.bounds.contains((b.lower+b.upper)/2) {
        let a = point(b.lower), e = point(b.upper)
        NSColor(calibratedRed:0.66,green:0.65,blue:0.56,alpha:1).setFill()
        NSRect(x:a.x,y:a.y,width:e.x-a.x,height:e.y-a.y).fill()
      }
      for address in CityAddresses.all where address.kind == .home || address.kind == .shop {
        let a = point(address.bounds.lower), b = point(address.bounds.upper)
        let homeColour = NSColor(calibratedRed:0.73,green:0.66,blue:0.52,alpha:1)
        let shopColour = NSColor(calibratedRed:0.77,green:0.55,blue:0.38,alpha:1)
        (address.kind == .home ? homeColour : shopColour).setFill()
        NSRect(x:a.x,y:a.y,width:b.x-a.x,height:b.y-a.y).fill()
      }
      for (name, p): (String, SIMD2<Float>) in [("North Works",[0,-209]), ("Mill Exchange",[-183,5]),
                                        ("East Gardens",[180,38]), ("South Maidan",[0,178])] {
        label(name,at:point(p),size:10,centered:true)
      }
    }
    for stop in stops where extent.contains(stop.point) { mark(stop.point, radius:scale == .region ? 3.0 : 1.6, color:.white) }
    let gold = NSColor(calibratedRed:1,green:0.80,blue:0.32,alpha:1)
    line(route, color: .black.withAlphaComponent(0.65), width: 4.5)
    line(route, color: gold, width: 2.5)
    if extent.contains(origin) { mark(origin,radius:5.8,color:.white); mark(origin,radius:3.7,color:.systemBlue) }
    if let target = destination, extent.contains(target.point) {
      let p = point(target.point)
      let diamond = NSBezierPath()
      diamond.move(to:NSPoint(x:p.x,y:p.y-6))
      diamond.line(to:NSPoint(x:p.x+6,y:p.y))
      diamond.line(to:NSPoint(x:p.x,y:p.y+6))
      diamond.line(to:NSPoint(x:p.x-6,y:p.y))
      diamond.close()
      gold.setFill()
      diamond.fill()
      NSColor.black.setStroke()
      diamond.lineWidth = 1.4
      diamond.stroke()
    }
    if scale == .region {
      for stop in stops where stop.kind == "Regional road" && extent.contains(stop.point) {
        let p = point(stop.point)
        label(stop.name,at:NSPoint(x:p.x+5,y:p.y-15),size:11)
      }
    }
    if let selected = destination, extent.contains(selected.point),
       scale == .city || selected.kind != "Regional road" {
      let p = point(selected.point)
      label(selected.name,at:NSPoint(x:p.x+6,y:p.y-16),size:11)
    }
    let distance: Float
    if localRegion || marketView {
      let width = extent.upper.x - extent.lower.x
      distance = width < 300 ? 25 : width < 600 ? 50 : width < 1200 ? 100 : 250
    } else {
      distance = scale == .city ? 50 : isDenseCoast ? 250 : 1000
    }
    let length = box.width * CGFloat(distance / (extent.upper.x-extent.lower.x))
    let x = box.minX+8, y = box.maxY-8
    NSColor.black.withAlphaComponent(0.8).setFill()
    NSRect(x:x-1,y:y-1,width:length+2,height:4).fill()
    NSColor.white.setFill()
    NSRect(x:x,y:y,width:length,height:2).fill()
    let scaleLabel = distance >= 1000 ? "1 km" : "\(Int(distance)) m"
    label(scaleLabel,at:NSPoint(x:x,y:y-15),size:10)
    NSGraphicsContext.restoreGraphicsState()
  }

  override func mouseDown(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    guard mapRect.contains(p) else { return }
    let nearest = locations.filter { extent.contains($0.point) }.map { d in
      let q = point(d.point)
      return (d, hypot(p.x-q.x,p.y-q.y))
    }.min { $0.1 < $1.1 }
    if let nearest, nearest.1 <= 15 { onSelect?(nearest.0) }
  }
}
