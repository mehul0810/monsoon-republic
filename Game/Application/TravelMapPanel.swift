import AegisCore
import AppKit
import MonsoonWorld
import simd

@MainActor
final class TravelMapPanel: NSView {
  let canvas: TravelMapCanvas
  private let scope = NSSegmentedControl(labels: ["Region", "Varsha city"], trackingMode: .selectOne, target: nil, action: nil)
  private let picker = NSPopUpButton()
  private let detail = NSTextField(labelWithString: "")
  private let follow = NSButton(title: "Set destination", target: nil, action: nil)
  private let clear = NSButton(title: "Clear destination", target: nil, action: nil)
  private let routeView = NSButton(title: "Show region", target: nil, action: nil)
  private let close = NSButton(title: "Close", target: nil, action: nil)
  private let footways: CityFootways?
  private let driving: Bool
  private let roadCar: Pose?
  private let originRoom: Bounds?
  private let onClose: () -> Void
  private let onPin: (TravelGuidance?) -> Void
  private var locations: [TravelDestination] = []
  private var selected: TravelDestination? { locations.indices.contains(picker.indexOfSelectedItem) ? locations[picker.indexOfSelectedItem] : nil }

  init(session: QuarterSession, guidance: TravelGuidance?, footways: CityFootways?,
       onClose: @escaping () -> Void, onPin: @escaping (TravelGuidance?) -> Void) {
    let initial = guidance?.destination ?? session.harbourStop
    let origin = session.scene.controlledPose.position
    let coast = session.isDenseCoast ? TravelDestination.coastLocations(for:session) : nil
    canvas = TravelMapCanvas(origin: origin, buildings: session.layout.buildings, coastLocations:coast)
    self.footways = footways
    driving = session.scene.driving
    roadCar = driving && session.regionalMovement && !session.isDenseCoast ? session.scene.car : nil
    originRoom = session.layout.interiors.values.first(where: { $0.bounds.contains(origin) })?.bounds
    self.onClose = onClose
    self.onPin = onPin
    super.init(frame:.zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    let title = NSTextField(labelWithString: "Travel map")
    title.font = .systemFont(ofSize: 21, weight: .semibold)
    let spacer = NSView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let top = NSStackView(views: [title, spacer, scope, routeView, close])
    let bottom = NSStackView(views: [picker, follow, clear])
    picker.setAccessibilityLabel("Destination")
    picker.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
    detail.lineBreakMode = .byTruncatingTail
    detail.font = .systemFont(ofSize: 12)
    detail.textColor = .secondaryLabelColor
    routeView.target = self
    routeView.action = #selector(toggleRouteView)
    scope.target = self; scope.action = #selector(changeScope)
    picker.target = self; picker.action = #selector(updateSelection)
    follow.target = self; follow.action = #selector(setTarget)
    clear.target = self; clear.action = #selector(clearTarget)
    close.target = self; close.action = #selector(dismiss)
    clear.isEnabled = guidance != nil
    canvas.onSelect = { [weak self] location in
      guard let self, let i = locations.firstIndex(of:location) else { return }
      picker.selectItem(at:i)
      updateSelection()
    }
    for child in [top, canvas, bottom, detail] {
      child.translatesAutoresizingMaskIntoConstraints = false
      addSubview(child)
      NSLayoutConstraint.activate([
        child.leadingAnchor.constraint(equalTo:leadingAnchor,constant:16),
        child.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-16)])
    }
    NSLayoutConstraint.activate([
      top.topAnchor.constraint(equalTo:topAnchor,constant:14),
      canvas.topAnchor.constraint(equalTo:top.bottomAnchor,constant:10),
      canvas.bottomAnchor.constraint(equalTo:bottom.topAnchor,constant:-10),
      bottom.bottomAnchor.constraint(equalTo:detail.topAnchor,constant:-5),
      detail.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-12)])
    if session.isDenseCoast {
      scope.setLabel("Coast · 2 km", forSegment:0)
      scope.setLabel("Market · 250 m", forSegment:1)
      scope.selectedSegment = DenseCoast.neighborhood.contains(initial?.point ?? origin) ? 1 : 0
    } else {
      scope.selectedSegment = (initial?.scale ?? (CityPlan.bounds.contains(origin) ? .city : .region)).rawValue
    }
    changeScope()
    if let d = initial, let i = locations.firstIndex(of:d) {
      picker.selectItem(at:i)
      updateSelection()
    }
  }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { true }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection([.command,.control,.option]).isEmpty,
       event.keyCode == 53 || event.keyCode == 46 {
      dismiss()
      return true
    }
    return super.performKeyEquivalent(with:event)
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 || event.keyCode == 46 { dismiss() }
    else { super.keyDown(with:event) }
  }
  @objc private func dismiss() { onClose() }
  @objc private func clearTarget() { onPin(nil); onClose() }
  @objc private func setTarget() {
    guard let target = selected else { return }
    let preciseThrough = originRoom.flatMap { room in
      canvas.route.firstIndex(where: { !room.contains($0) })
    }
    // A driving line is not a safe pedestrian route after parking.
    onPin(TravelGuidance(destination:target,path:driving ? [] : canvas.route,preciseThrough:preciseThrough))
    onClose()
  }
  @objc private func changeScope() {
    canvas.marketView = canvas.isDenseCoast && scope.selectedSegment == 1
    canvas.scale = canvas.isDenseCoast ? .region : (TravelMapScale(rawValue:scope.selectedSegment) ?? .region)
    locations = canvas.locations
    picker.removeAllItems()
    picker.addItems(withTitles: locations.map(\.name))
    if let nearest = locations.indices.min(by:{ simd_distance_squared(canvas.origin,locations[$0].point) < simd_distance_squared(canvas.origin,locations[$1].point) }) {
      picker.selectItem(at:nearest)
    }
    updateSelection()
  }
  @objc private func toggleRouteView() {
    canvas.regionalOverview.toggle()
    routeView.title = canvas.regionalOverview ? (driving ? "Show road route" : "Show walking route") : "Show region"
  }

  @objc private func updateSelection() {
    canvas.destination = selected
    canvas.route = []
    follow.isEnabled = selected != nil
    guard let location = selected else {
      routeView.isHidden = true
      detail.stringValue = "No destinations in this view"
      canvas.needsDisplay = true
      return
    }
    if let car = roadCar {
      canvas.route = RoadItinerary.route(from: car, to: location) ?? []
    } else if !driving {
      if location.scale == .region {
        let path = RegionalWalkingDirections.route(from:canvas.origin,to:location.point) ?? []
        canvas.route = canvas.isDenseCoast ? TravelDestination.coastRoute(path) : path
      } else if CityPlan.bounds.contains(canvas.origin) {
        canvas.route = footways?.route(from:canvas.origin,to:location.point,
          interiorObstacles: QuarterLandmarks.furniture + QuarterSession.benchLegs
            + [TeaResident.stool, QuarterSession.serviceCounter]) ?? []
      }
    }
    canvas.regionalOverview = false
    routeView.title = "Show region"
    routeView.isHidden = canvas.marketView || location.scale != .region || canvas.route.count < 2
    var travel: String
    if !canvas.route.isEmpty {
      let length = zip(canvas.route,canvas.route.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0,$1.1) }
      travel = (driving ? "Road route" : "Walking route") + " · \(Int(length.rounded())) m"
    } else {
      let d = simd_distance(canvas.origin,location.point)
      travel = canvas.isDenseCoast && d < 1000
        ? "Direct distance · \(Int(d.rounded())) m"
        : String(format:"Direct distance · %.2f km",d/1000)
    }
    detail.stringValue = location.kind + " · " + travel + "     ● You · ◆ Destination · N ↑"
    canvas.needsDisplay = true
  }
}
