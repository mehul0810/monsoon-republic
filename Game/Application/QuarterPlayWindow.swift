import AegisCore
import AppKit
import MetalKit
import MonsoonMissions
import MonsoonWorld
import QuartzCore

extension QuarterInput {
  mutating func receive(_ event: NSEvent) {
    switch event.type {
    case .keyDown: key(event.keyCode, pressed: true, repeated: event.isARepeat)
    case .keyUp: key(event.keyCode, pressed: false)
    case .flagsChanged:
      shift = event.modifierFlags.contains(.shift)
      control = event.modifierFlags.contains(.control)
    default: break
    }
  }
}

@MainActor
final class QuarterPlayView: MTKView {
  var session: QuarterSession
  private(set) var captured = false
  init(device: any MTLDevice, layout: StreetLayout) {
    session = QuarterSession(layout)
    super.init(frame: .zero, device: device)
  }
  required init(coder: NSCoder) { fatalError("QuarterPlayView requires a district") }
  override var acceptsFirstResponder: Bool { true }
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    guard window?.isKeyWindow == true, !captured else { return }
    if CGAssociateMouseAndMouseCursorPosition(0) == .success {
      captured = true
      NSCursor.hide()
    }
  }
  func releaseLook() {
    if captured {
      captured = false
      CGAssociateMouseAndMouseCursorPosition(1)
      NSCursor.unhide()
    }
    session.focusLost()
  }
  override func mouseMoved(with event: NSEvent) {
    if captured { session.look(dx: Float(event.deltaX), dy: Float(event.deltaY)) }
  }
  override func scrollWheel(with event: NSEvent) {
    guard window?.isKeyWindow == true else { return }
    session.zoom(Float(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.12 : 1))
  }
  override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {
      if captured { releaseLook() } else { window?.performClose(nil) }
      return
    }
    if event.modifierFlags.contains(.command) {
      super.keyDown(with: event)
      return
    }
    session.input.receive(event)
  }
  override func keyUp(with event: NSEvent) { session.input.receive(event) }
  override func flagsChanged(with event: NSEvent) {
    session.input.receive(event)
  }
  override func resignFirstResponder() -> Bool {
    releaseLook()
    return super.resignFirstResponder()
  }
}

@MainActor
private final class QuarterPlayHost: NSObject, NSApplicationDelegate, NSWindowDelegate,
  MTKViewDelegate
{
  let renderer: QuarterPlayRenderer
  let view: QuarterPlayView
  let window: NSWindow
  var objective: StreetRouteObjective
  let summary = NSTextField(labelWithString: "")
  let hint = NSTextField(labelWithString: "")
  let recordURL: URL?
  private var presented: [Double?] = []
  private var sizes = Set<String>()
  private var submittedAfterPause = Set<Int>()
  private var previous: Double?
  private let slots = DispatchSemaphore(value: 3)
  private var saved = false
  init(_ renderer: QuarterPlayRenderer, layout: StreetLayout, room: StreetInterior, output: URL?) {
    self.renderer = renderer
    view = QuarterPlayView(device: renderer.device, layout: layout)
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
      styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false
    )
    objective = StreetRouteObjective(room: room, marker: layout.goal)
    recordURL = output
    super.init()
  }
  func applicationDidFinishLaunching(_ note: Notification) {
    let menu = NSMenu()
    let appMenu = NSMenu()
    let item = NSMenuItem()
    menu.addItem(item)
    item.submenu = appMenu
    appMenu.addItem(
      withTitle: "Quit Monsoon Republic", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    NSApp.mainMenu = menu
    window.title = "Monsoon Republic · Varsha Quarter"
    window.minSize = NSSize(width: 660, height: 440)
    window.delegate = self
    window.acceptsMouseMovedEvents = true
    view.colorPixelFormat = .bgra8Unorm_srgb
    view.framebufferOnly = true
    view.preferredFramesPerSecond = 60
    window.contentView = view
    let panel = NSVisualEffectView()
    panel.material = .hudWindow
    panel.blendingMode = .withinWindow
    panel.state = .active
    panel.wantsLayer = true
    panel.layer?.cornerRadius = 9
    panel.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(panel)
    summary.font = .systemFont(ofSize: 14, weight: .semibold)
    summary.textColor = .white
    hint.font = .systemFont(ofSize: 12)
    hint.textColor = .white
    hint.lineBreakMode = .byWordWrapping
    hint.maximumNumberOfLines = 2
    let stack = NSStackView(views: [summary, hint])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 4
    stack.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(stack)
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      panel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
      panel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: 16),
      stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
      stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
      stack.topAnchor.constraint(equalTo: panel.topAnchor, constant: 8),
      stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -8),
    ])
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    view.delegate = self
  }
  func windowDidResignKey(_ note: Notification) {
    if recordURL != nil { submittedAfterPause.insert(presented.count) }
    view.releaseLook()
    previous = nil
    view.isPaused = true
  }
  func windowDidBecomeKey(_ note: Notification) {
    previous = nil
    view.isPaused = false
  }
  func applicationDidResignActive(_ note: Notification) {
    view.releaseLook()
    previous = nil
  }
  func windowWillClose(_ note: Notification) {
    view.releaseLook()
    save()
    NSApp.terminate(nil)
  }
  func applicationWillTerminate(_ note: Notification) {
    view.releaseLook()
    save()
  }
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
  func draw(in _: MTKView) {
    guard window.isKeyWindow else { return }
    let now = CACurrentMediaTime()
    let before = view.session.restartCount
    view.session.advance(min(0.1, max(0, now - (previous ?? now))))
    previous = now
    let s = view.session
    if s.restartCount != before { objective.reset() }
    objective.advance(s.scene)
    let title =
      objective.stage == .visitRoom && !s.scene.driving
      ? "Enter Varsha Tea under the teal awning"
      : objective.stage == .visitRoom
        ? "Stop and return to Varsha Tea"
        : (objective.stage == .driveToMarker && !s.scene.driving
          ? "Return to the hatchback" : objective.instruction)
    let help =
      s.scene.driving
      ? "\(s.scene.speed < -0.03 ? "R · " : "")\(Int((abs(s.scene.speed)*3.6).rounded())) km/h · W accelerate · S brake / reverse · A D steer"
      : "WASD move · Shift sprint · C / Ctrl crouch · Z squat · Space jump · V view"
    let visitingCounter =
      !s.scene.driving && objective.stage == .driveToMarker
      && s.layout.interiors[DistrictLayout.bootstrapRoomIndex]?.bounds.contains(
        s.scene.player.position, margin: -0.3) == true
    let service =
      s.canServeTea
      ? (s.teaFill >= 1
        ? "Cutting chai ready · Hold G for counter view"
        : s.dispensing
          ? "Pouring chai · Hold F to fill · G counter view"
          : "Hold F to pour cutting chai · Hold G for counter view") : nil
    let contextAction = s.interaction.prompt
    let boarding = s.transfer.map {
      $0.entering ? "Boarding the hatchback" : "Stepping out of the hatchback"
    }
    let text =
      boarding ?? (s.eventTime > 0 && s.spokenLine ? s.event : nil) ?? service
      ?? contextAction
      ?? ((s.eventTime > 0 ? s.event + "   ·   " : "")
        + (visitingCounter && s.teaFill < 1
          ? "Try the brass tea urn, or return to the car" : title))
    if summary.stringValue != text { summary.stringValue = text }
    let place =
      s.layout.interiors[QuarterLandmarks.hospital]?.bounds.contains(
        s.scene.player.position, margin: -0.28) == true
      ? "Nira Hospital"
      : s.layout.interiors[QuarterLandmarks.tickets]?.bounds.contains(
        s.scene.player.position, margin: -0.28) == true ? "City Tickets" : nil
    let controls =
      s.cityClock.display + " · " + (place.map { $0 + " · " } ?? "")
      + (boarding == nil ? help : "Mouse to look")
      + (view.captured ? " · Esc release" : " · Click street to look") + " · R reset"
    if hint.stringValue != controls { hint.stringValue = controls }
    guard slots.wait(timeout: .now()) == .success else { return }
    guard let drawable = view.currentDrawable, let command = renderer.queue.makeCommandBuffer()
    else {
      slots.signal()
      return
    }
    do { try renderer.encode(s, into: drawable.texture, command: command) } catch {
      slots.signal()
      view.isPaused = true
      view.releaseLook()
      summary.stringValue = "Rendering stopped: \(error)"
      return
    }
    if recordURL != nil, presented.count < 8193 {
      let index = presented.count
      presented.append(nil)
      let size = "\(drawable.texture.width) × \(drawable.texture.height)"
      drawable.addPresentedHandler { [weak self] display in
        let time = display.presentedTime
        Task { @MainActor in
          guard let self, time.isFinite, time > 0 else { return }
          self.presented[index] = time
          self.sizes.insert(size)
        }
      }
    }
    let semaphore = slots
    command.addCompletedHandler { _ in semaphore.signal() }
    command.present(drawable)
    command.commit()
  }
  private func save() {
    guard let recordURL, !saved else { return }
    saved = true
    let intervals = presented.indices.dropFirst().compactMap { i -> String? in
      guard !submittedAfterPause.contains(i), let a = presented[i - 1], let b = presented[i], b > a
      else { return nil }
      return String((b - a) * 1000)
    }
    print(
      "Presentation callbacks \(presented.compactMap{$0}.count)/\(presented.count); dimensions \(sizes.sorted()); \(intervals.count) adjacent intervals"
    )
    guard !intervals.isEmpty else { return }
    do {
      try Data((intervals.joined(separator: "\n") + "\n").utf8).write(
        to: recordURL, options: .withoutOverwriting)
    } catch { print("Could not save intervals: \(error)") }
  }
}

@MainActor
enum QuarterPlayWindow {
  static func run(
    renderer: QuarterPlayRenderer, layout: StreetLayout, room: StreetInterior, output: URL?
  ) {
    let app = NSApplication.shared
    let host = QuarterPlayHost(renderer, layout: layout, room: room, output: output)
    app.setActivationPolicy(.regular)
    app.delegate = host
    withExtendedLifetime(host) { app.run() }
  }
}
