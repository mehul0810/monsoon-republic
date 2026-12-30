import AegisCore
import AegisMetal
import AegisPlatform
import AppKit
import MetalKit
import MonsoonMissions
import MonsoonWorld
import os
import QuartzCore

extension QuarterInput {
  mutating func receive(_ event: NSEvent) {
    switch event.type {
    case .keyDown: key(event.keyCode, pressed: true, repeated: event.isARepeat)
    case .keyUp: key(event.keyCode, pressed: false)
    case .flagsChanged:
      shift = event.modifierFlags.contains(.shift)
      option = event.modifierFlags.contains(.option)
      control = event.modifierFlags.contains(.control)
    default: break
    }
  }
}

// Completions run off the main thread. Close admission before releasing a frame
// slot, even when the main queue has not yet shown the recovery message.
final class QuarterFrameHealth: Sendable {
  private let stopped = OSAllocatedUnfairLock(initialState: false)
  var failed: Bool { stopped.withLock { $0 } }

  func shouldPause(requested: Bool) -> Bool { requested || failed }

  func recordCompletion(success: Bool) -> Bool {
    guard !success else { return false }
    return stopped.withLock { failed in
      guard !failed else { return false }
      failed = true
      return true
    }
  }
}

@MainActor
final class QuarterPlayView: MTKView {
  let frameHealth = QuarterFrameHealth()
  var session: QuarterSession
  private(set) var captured = false
  var replaysRoute = false
  var homeKeys: BungalowKeyControls?
  var reloadMaterials: (() -> Void)?
  var openMap: (() -> Void)?
  var openConversation: ((Int) -> Void)?
  var openEvening: (() -> Void)?
  init(device: any MTLDevice, layout: StreetLayout) {
    session = QuarterSession(layout)
    super.init(frame: .zero, device: device)
  }
  required init(coder: NSCoder) { fatalError("QuarterPlayView requires a district") }
  override var acceptsFirstResponder: Bool { true }
  override func mouseDown(with event: NSEvent) {
    guard !replaysRoute, !frameHealth.failed else { return }
    if homeKeys?.preview != nil { homeKeys?.closePreview(); return }
    window?.makeFirstResponder(self)
    guard window?.isKeyWindow == true, !captured else { return }
    if CGAssociateMouseAndMouseCursorPosition(0) == .success {
      captured = true
      NSCursor.hide()
    }
  }
  func releasePointer() {
    if captured {
      captured = false
      CGAssociateMouseAndMouseCursorPosition(1)
      NSCursor.unhide()
    }
  }
  func releaseLook() {
    releasePointer()
    session.focusLost()
    homeKeys?.closePreview()
  }
  override func mouseMoved(with event: NSEvent) {
    if captured, !frameHealth.failed, session.visitShot == nil { session.look(dx: Float(event.deltaX), dy: Float(event.deltaY)) }
  }
  override func scrollWheel(with event: NSEvent) {
    guard !replaysRoute, !frameHealth.failed, homeKeys?.preview == nil, session.visitShot == nil, window?.isKeyWindow == true else { return }
    session.zoom(Float(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.12 : 1))
  }
  override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
  override func keyDown(with event: NSEvent) {
    if frameHealth.failed {
      if event.keyCode == 53 { window?.performClose(nil) }
      else if event.modifierFlags.contains(.command) { super.keyDown(with: event) }
      return
    }
    if !event.modifierFlags.contains(.command),
       homeKeys?.press(event.keyCode,repeated:event.isARepeat,in:&session) == true {
      if let index = homeKeys?.takeConversationTarget() { openConversation?(index) }
      if homeKeys?.takeEveningRequest() == true { openEvening?() }
      return
    }
    if event.keyCode == 15, !event.isARepeat, !replaysRoute,
       event.modifierFlags.intersection([.command,.control,.option,.shift]) == .option,
       let reloadMaterials {
      reloadMaterials()
      return
    }
    if event.keyCode == 46, !KavyaBungalow.isLayout(session.layout), !replaysRoute, !event.isARepeat, event.modifierFlags.intersection([.command,.control,.option]).isEmpty {
      openMap?()
      return
    }
    if event.keyCode == 53 {
      if captured { releaseLook() } else { window?.performClose(nil) }
      return
    }
    if event.modifierFlags.contains(.command) {
      super.keyDown(with: event)
      return
    }
    if !replaysRoute { session.input.receive(event) }
  }
  override func keyUp(with event: NSEvent) {
    guard !frameHealth.failed else { return }
    homeKeys?.release(event.keyCode)
    session.input.receive(event)
  }
  override func flagsChanged(with event: NSEvent) {
    guard !frameHealth.failed else { return }
    session.input.receive(event)
  }
  override func resignFirstResponder() -> Bool {
    releaseLook()
    return super.resignFirstResponder()
  }
}

@MainActor
private final class QuarterPlayHost: NSObject, NSApplicationDelegate, NSWindowDelegate,
  MTKViewDelegate, @preconcurrency CAMetalDisplayLinkDelegate
{
  let renderer: QuarterPlayRenderer
  let view: QuarterPlayView
  let window: NSWindow
  private let contextKeys = BungalowKeyHUD(frame:.zero)
  private let appearanceKeys = BungalowKeyHUD(frame:.zero)
  private let appearanceBackdrop = BungalowKeyBackdrop()
  private var nextContextRefresh = 0.0
  private var map: TravelMapPanel?
  private var showingConversation = false
  private var socialSave: BungalowSocialSave?
  private var savedProfile = BungalowSocialSave.Profile()
  private var attemptedProfile: BungalowSocialSave.Profile?
  private var currentBungalowProfile: BungalowSocialSave.Profile {
    .init(history: view.session.bungalowNeighbors.history, evening: view.session.bungalowEveningProgress)
  }
  private let relationship = NSTextField(labelWithString: "")
  private let socialSaveStatus = NSTextField(labelWithString: "")
  private let teaAudio = TeaAudio()
  private let bungalowAudio = BungalowSoloAudio()
  private var failedTrack: BungalowSoloEvening.Audio?

  private func refreshBungalowAudio(paused: Bool) {
    guard view.homeKeys != nil, replay == nil else { return }
    let state = view.session.bungalowSolo.progress
    if paused || failedTrack != state.audio {
      failedTrack = nil
      if !bungalowAudio.update(state.audio, volume: state.volume, ball: state.cricketBall, paused: paused) {
        failedTrack = state.audio
        view.session.reportBungalowEvening("Audio is unavailable. The radio score is still shown on screen.")
      }
    }
  }
  private let idrisStart: Bool
  private var guidance: TravelGuidance?
  private var drivingDirections = DrivingDirections()
  private let inset = DrivingInset(frame:.zero)
  var objective: StreetRouteObjective
  let summary = NSTextField(labelWithString: "")
  let hint = NSTextField(labelWithString: "")
  let urgeReadout = NSTextField(labelWithString:"")
  let directions = NSTextField(labelWithString: "")
  let recordURL: URL?
  let replay: QuarterPresentationReplay?
  private var capture: NativePresentationCapture?
  private var startsPresentationSegment = false
  private var previous: Double?
  private var displayLink: CAMetalDisplayLink?
  private let slots: DispatchSemaphore
  private var submissionNumber: UInt64 = 0
  private let presentedNumber = OSAllocatedUnfairLock(initialState: UInt64(0))
  private final class Presentation: @unchecked Sendable {
    let drawable: any CAMetalDrawable
    init(_ drawable: any CAMetalDrawable) { self.drawable = drawable }
  }
  private let resolution: RegionalResolution?
  private var driveTemporal = false
  private var driveHistory: RegionalReconstruction?
  private var requestMetal4 = false
  private var metal4: RegionalReconstruction?
  private let replayCommands = DispatchGroup()
  private let replayCommandFailed = OSAllocatedUnfairLock(initialState: false)
  private var replaySubmitted = 0
  private var replayFinished = false
  init(_ renderer: QuarterPlayRenderer, layout: StreetLayout, room: StreetInterior, output: URL?,
       replay: QuarterPresentationReplay?, initialSession: QuarterSession?) {
    let adaptive = RegionalResolution.enabledForPlay
      && layout.footprint == RegionalAtlas.bounds && replay == nil && output == nil
    let spatial4 = RegionalAtlas.landscape && layout.footprint == RegionalAtlas.bounds
      && replay == nil && output == nil && ProcessInfo.processInfo.environment["MR_METAL4_SPATIAL"] == "1"
    let temporal = !spatial4 && RegionalAtlas.landscape && layout.footprint == RegionalAtlas.bounds
      && replay == nil && output == nil && ProcessInfo.processInfo.environment["MR_DRIVE_TEMPORAL"] == "1"
    driveTemporal = temporal
    renderer.useMetal4Scene = RegionalAtlas.landscape && layout.footprint == RegionalAtlas.bounds
      && replay == nil && output == nil && ProcessInfo.processInfo.environment["MR_METAL4_SCENE"] == "1"
    requestMetal4 = spatial4
    resolution = adaptive && !spatial4 && !temporal && !renderer.useMetal4Scene ? RegionalResolution(device:renderer.device) : nil
    let capacity = renderer.schedulesScene && !temporal ? 2 :
      (adaptive || spatial4 || temporal || renderer.useMetal4Scene ? 1 : 3)
    slots = DispatchSemaphore(value: capacity)
    self.renderer = renderer
    self.replay = replay
    idrisStart = initialSession != nil
    view = QuarterPlayView(device: renderer.device, layout: layout)
    if let initialSession { view.session = initialSession }
    view.replaysRoute = replay != nil
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: replay == nil ? 1100 : 1120,
                          height: replay == nil ? 680 : 630),
      styleMask: replay == nil ? [.titled, .resizable, .closable, .miniaturizable] : [.titled, .closable],
      backing: .buffered, defer: false
    )
    objective = StreetRouteObjective(room: room, marker: layout.goal)
    recordURL = output
    if replay == nil, output == nil, !TeaStudy.capture, !idrisStart {
      if KavyaBungalow.isLayout(layout) || (view.session.regionalMovement && !view.session.isDenseCoast) {
        view.session.weather = QuarterWeather(seed: UInt64.random(in: .min ... .max))
      }
      if view.session.regionalMovement { PedestrianSound.prepare() }
    }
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
    window.title = view.session.isDenseCoast ? "Monsoon Republic · Coastal Market" :
      KavyaBungalow.isLayout(view.session.layout) ? "Monsoon Republic · Kavya’s Bungalow" : "Monsoon Republic · Varsha Quarter"
    window.minSize = NSSize(width: 660, height: 440)
    window.delegate = self
    window.acceptsMouseMovedEvents = true
    view.colorPixelFormat = .bgra8Unorm_srgb
    view.framebufferOnly = true
    view.preferredFramesPerSecond = 60
    if recordURL != nil, replay == nil { capture = NativePresentationCapture(device: renderer.device) }
    window.contentView = view
    if let replay {
      view.autoResizeDrawable = false
      print("Varsha 4K presentation replay | \(renderer.device.name) | \(replay.frames.count) steps per lap")
      DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(240)) { [weak self] in
        guard let self, !replayFinished else { return }
        failReplay("replay timed out")
      }
    }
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
    summary.maximumNumberOfLines = 2
    summary.lineBreakMode = .byWordWrapping
    hint.font = .systemFont(ofSize: 12)
    hint.textColor = .white
    hint.lineBreakMode = .byWordWrapping
    hint.maximumNumberOfLines = 2
    directions.font = .systemFont(ofSize: 13, weight: .medium)
    directions.textColor = .white
    directions.isHidden = true
    directions.maximumNumberOfLines = 2
    directions.lineBreakMode = .byWordWrapping
    urgeReadout.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
    urgeReadout.textColor = .white
    urgeReadout.isHidden = true
    relationship.font = .systemFont(ofSize: 13, weight: .semibold)
    relationship.textColor = .white
    relationship.isHidden = true
    socialSaveStatus.font = .systemFont(ofSize: 12)
    socialSaveStatus.textColor = .white
    socialSaveStatus.isHidden = true
    let stack = NSStackView(views: [summary, relationship, socialSaveStatus, urgeReadout, contextKeys, directions, hint])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 4
    stack.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(stack)
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
      panel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
      panel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
      stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
      stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
      stack.topAnchor.constraint(equalTo: panel.topAnchor, constant: 8),
      stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -8),
    ])
    if view.session.regionalMovement && !view.session.isDenseCoast && replay == nil && recordURL == nil {
      inset.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(inset)
      NSLayoutConstraint.activate([
        inset.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-16),
        inset.topAnchor.constraint(equalTo:view.topAnchor,constant:16),
        inset.widthAnchor.constraint(equalToConstant:DrivingChart.size.width),
        inset.heightAnchor.constraint(equalToConstant:DrivingChart.size.height)
      ])
    }
    view.openMap = { [weak self] in self?.showTravelMap() }
    if RegionalAtlas.CoastMarket.surfaceStudy, view.session.layout.footprint == RegionalAtlas.bounds,
       let path = ProcessInfo.processInfo.environment["MR_FINISH_DIRECTORY"], path.hasPrefix("/") {
      let directory = URL(fileURLWithPath:path,isDirectory:true)
      view.reloadMaterials = { [weak self] in
        do {
          if try self?.renderer.reloadFinishes(from:directory) == true { print("Market finishes replaced") }
        } catch { print("Invalid market finishes. Keeping the previous pair.") }
      }
    }
    if replay == nil, KavyaBungalow.isLayout(view.session.layout) {
      if recordURL == nil, let url = BungalowSocialSave.playerFile {
        let store = BungalowSocialSave(url: url)
        do {
          savedProfile = try store.loadProfile()
          view.session.bungalowNeighbors.history = savedProfile.history
          view.session.bungalowEveningProgress = savedProfile.evening
          socialSave = store
          if let photo = try? BungalowPhotography.load(from: url.deletingLastPathComponent().appendingPathComponent("bungalow-photo.bgra")) {
            try? renderer.displayBungalowPhoto(photo)
          }
        } catch {
          showSocialSaveError("The bungalow save could not be read. This session’s changes stay in memory.")
        }
      }
      view.openConversation = { [weak self] index in self?.showConversation(with: index) }
      view.openEvening = { [weak self] in self?.showEvening() }
      view.homeKeys = BungalowKeyControls(
        clips:Set(HomeAction.allCases.compactMap { $0.clip?.rawValue }.filter(renderer.supportsHomeClip))
          .union(BungalowWardrobeDressing.clipIDs.filter(renderer.supportsHomeClip))
          .union(BungalowStationaryPose.clipIDs.filter(renderer.supportsHomeClip))
          .union(renderer.supportsHomeBookPickup ? ["bookReach"] : []),
        layers:BungalowAppearance.Layer.allCases.filter(renderer.supportsHomeLayer),
        expressions:Set(BungalowAppearance.Expression.allCases.filter(renderer.supportsHomeExpression)),
        variants:renderer.supportedHomeVariants)
      appearanceBackdrop.material = .hudWindow
      appearanceBackdrop.blendingMode = .withinWindow
      appearanceBackdrop.state = .active
      appearanceBackdrop.wantsLayer = true
      appearanceBackdrop.layer?.cornerRadius = 10
      appearanceBackdrop.translatesAutoresizingMaskIntoConstraints = false
      appearanceBackdrop.isHidden = true
      appearanceKeys.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(appearanceBackdrop)
      appearanceBackdrop.addSubview(appearanceKeys)
      NSLayoutConstraint.activate([
        appearanceBackdrop.topAnchor.constraint(equalTo:view.topAnchor,constant:18),
        appearanceBackdrop.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-18),
        appearanceBackdrop.widthAnchor.constraint(equalToConstant:249),
        appearanceKeys.topAnchor.constraint(equalTo:appearanceBackdrop.topAnchor,constant:12),
        appearanceKeys.bottomAnchor.constraint(equalTo:appearanceBackdrop.bottomAnchor,constant:-12),
        appearanceKeys.leadingAnchor.constraint(equalTo:appearanceBackdrop.leadingAnchor,constant:12),
        appearanceKeys.trailingAnchor.constraint(equalTo:appearanceBackdrop.trailingAnchor,constant:-12)
      ])
    }
    window.center()
    if replay != nil {
      view.layoutSubtreeIfNeeded()
      view.drawableSize = CGSize(width: QuarterPresentationReplay.width, height: QuarterPresentationReplay.height)
    }
    view.delegate = self
    if let layer = view.layer as? CAMetalLayer {
      view.isPaused = true
      let link = CAMetalDisplayLink(metalLayer: layer)
      link.delegate = self
      link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
      link.preferredFrameLatency = 1
      link.isPaused = true
      displayLink = link
      link.add(to: .main, forMode: .common)
    }
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    NSApp.activate()
  }
  private func refreshHomeKeys(_ session: QuarterSession, controls: BungalowKeyControls) {
    let prompts = controls.prompts(in:session).filter { controls.preview == nil || $0.key == BungalowKeyControls.emergencyKey }
    let label = controls.preview == nil && session.bungalowIntimate.scene == nil ? session.bungalowRelationshipLabel : nil
    if relationship.stringValue != (label ?? "") { relationship.stringValue = label ?? "" }
    relationship.isHidden = label == nil
    let urgePercent = Int(session.hygiene.urge * 100)
    let readout = "Toilet urge \(urgePercent)%"
    if urgeReadout.stringValue != readout { urgeReadout.stringValue = readout }
    urgeReadout.isHidden = false
    urgeReadout.textColor = urgePercent >= 80 ? NSColor(calibratedRed:1,green:0.81,blue:0.55,alpha:1) : .white
    contextKeys.show(prompts.map { .init(key:$0.keycap,text:$0.label,active:$0.key == 14 || $0.command == .skipVisit || $0.command == .pullBack) })
    let rows: [BungalowKeyHUD.Row]
    switch controls.preview {
    case .wardrobe:
      rows = controls.layers.enumerated().map { index,layer in
        let current = session.homeAppearance.selectedItem(for:layer).name
        let action = session.homeAppearance.isVisible(layer) ? "Remove" : "Wear"
        return .init(key:String(index + 1),text:action + " " + current.lowercased(),active:index == controls.layerIndex)
      } + (session.canRefreshWetClothes ? [.init(key:"Y",text:"Change into dry clothes",active:true)] : [])
        + [.init(key:"↑ ↓",text:"Select layer"),.init(key:"← →",text:"Change style"),.init(key:"Esc",text:"Return to game")]
    case .face:
      rows = BungalowAppearance.Expression.allCases.enumerated().compactMap { index,expression in
        guard controls.expressions.contains(expression) else { return nil }
        return .init(key:String(index + 1),text:expression.rawValue.capitalized,active:expression == session.homeAppearance.expression)
      } + [.init(key:"Esc",text:"Return to game")]
    case nil:
      rows = controls.showsHelp && session.visitShot == nil ? [
        .init(key:"E",text:"Nearby action or finish"),
        .init(key:"Q",text:"Alternate action"),
        .init(key:"G",text:"Door or fixture"),
        .init(key:"F",text:"Facial expressions"),
        .init(key:"I",text:"Invite a familiar neighbor"),
        .init(key:"N",text:"Choose a line or write your own"),
        .init(key:"M",text:"Pick up or return the living room notebook"),
        .init(key:"O",text:"Activities at this spot"),
        .init(key:"B",text:"Gather mint, make or share tea"),
        .init(key:"T",text:"Relieve bladder from 20%"),
        .init(key:"K",text:"Clean nearby wet spot"),
        .init(key:"H",text:"Hide controls")
      ] : []
    }
    appearanceBackdrop.isHidden = rows.isEmpty
    appearanceKeys.show(rows)
  }

  private func showConversation(with index: Int) {
    guard !showingConversation, view.session.focusedBungalowNeighbor == index else { return }
    let choices = view.session.bungalowConversationChoices(for: index)
    guard !choices.isEmpty else { return }
    pauseForBungalowSheet()

    let alert = NSAlert()
    alert.messageText = "Speak to " + view.session.bungalowNeighbors.people[index].name
    alert.informativeText = view.session.bungalowNeighbors.people[index].outfit == .elenaGreenDress
      ? "Choose a line or write something like “I like that green dress on you.”"
      : "Choose a line or type a short compliment about the outfit they’re wearing."
    alert.addButton(withTitle: "Send")
    alert.addButton(withTitle: "Cancel")
    let picker = NSPopUpButton()
    picker.addItems(withTitles: choices.map(\.rawValue) + ["Write your own…"])
    picker.setAccessibilityLabel("Conversation choice")
    let text = NSTextField()
    text.placeholderString = "I like your outfit."
    text.setAccessibilityLabel("Write your own line")
    // A typed line takes priority only when the player selected Write your own.
    let accessory = NSStackView(views: [picker, text])
    accessory.orientation = .vertical
    accessory.alignment = .leading
    accessory.spacing = 8
    accessory.frame = NSRect(x: 0, y: 0, width: 360, height: 58)
    picker.widthAnchor.constraint(equalToConstant: 360).isActive = true
    text.widthAnchor.constraint(equalToConstant: 360).isActive = true
    text.isEnabled = false
    let selection = BungalowConversationSelection(text: text, customIndex: choices.count)
    picker.target = selection
    picker.action = #selector(BungalowConversationSelection.changed(_:))
    alert.accessoryView = accessory
    alert.beginSheetModal(for: window) { [weak self] result in
      withExtendedLifetime(selection) {
        guard let self else { return }
        if !self.view.frameHealth.failed, result == .alertFirstButtonReturn {
          let selected = picker.indexOfSelectedItem
          if choices.indices.contains(selected) {
            self.view.session.bungalowConversation(with: index, choice: choices[selected])
          } else if !self.view.session.bungalowConversation(with: index, typed: text.stringValue) {
            self.view.session.event = "Enter a short line of up to 180 characters."
            self.view.session.eventTime = 5
          }
          self.saveRelationships()
        }
        self.resumeAfterBungalowSheet()
      }
    }
  }

  private func showEvening() {
    guard !showingConversation else { return }
    let choices = view.session.bungalowEveningChoices()
    guard !choices.isEmpty else { return }
    pauseForBungalowSheet()

    let alert = NSAlert()
    alert.messageText = view.session.bungalowIntimate.scene == nil ? "Activities here" : "Close moment"
    alert.addButton(withTitle: "Choose")
    alert.addButton(withTitle: "Cancel")

    let picker = NSPopUpButton()
    for (index, choice) in choices.enumerated() {
      if index == 0 || choices[index - 1].group != choice.group {
        let heading = NSMenuItem(title: choice.group, action: nil, keyEquivalent: "")
        heading.isEnabled = false
        picker.menu?.addItem(heading)
      }
      picker.addItem(withTitle: choice.title)
      picker.lastItem?.representedObject = index
    }
    picker.select(picker.itemArray.first(where: { $0.representedObject != nil }))
    picker.setAccessibilityLabel("Available activities")
    let text = NSTextField()
    text.setAccessibilityLabel("Activity text")
    let stack = NSStackView(views: [picker, text])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.frame = NSRect(x: 0, y: 0, width: 425, height: 58)
    picker.widthAnchor.constraint(equalToConstant: 425).isActive = true
    text.widthAnchor.constraint(equalToConstant: 425).isActive = true

    let selection = BungalowEveningSelection(choices: choices, text: text)
    picker.target = selection
    picker.action = #selector(BungalowEveningSelection.changed(_:))
    selection.update(picker)
    alert.accessoryView = stack
    alert.beginSheetModal(for: window) { [weak self] result in
      withExtendedLifetime(selection) {
        guard let self else { return }
        if !self.view.frameHealth.failed, result == .alertFirstButtonReturn, let index = picker.selectedItem?.representedObject as? Int,
           choices.indices.contains(index) {
          if !self.view.session.performBungalowEvening(choices[index].id, text: text.isEnabled ? text.stringValue : nil) {
            self.view.session.reportBungalowEvening("That activity is unavailable here, or the entry was empty or too long.")
          }
          self.takePendingBungalowPhoto()
          self.saveRelationships()
        }
        self.resumeAfterBungalowSheet()
      }
    }
  }

  private func takePendingBungalowPhoto() {
    guard view.session.bungalowPortraitTimer == 0, let request = view.session.bungalowPhotoRequest else { return }
    view.session.bungalowPhotoRequest = nil
    do {
      let photo = try renderer.takeBungalowPhoto(view.session, subject: request)
      try renderer.displayBungalowPhoto(photo)
      if let store = socialSave {
        try BungalowPhotography.save(photo, to: store.url.deletingLastPathComponent().appendingPathComponent("bungalow-photo.bgra"))
      }
      let line: String
      if case .portrait(let index) = request {
        line = view.session.bungalowNeighbors.people[index].name + ": That one can go in the living room."
      } else { line = "You put the garden photo in the living-room frame." }
      view.session.reportBungalowEvening(line)
    } catch {
      view.session.reportBungalowEvening("The photo couldn’t be captured or saved from here.")
    }
  }

  private func pauseForBungalowSheet() {
    refreshBungalowAudio(paused: true)
    view.releaseLook()
    showingConversation = true
    previous = nil
    setRenderingPaused(true)
  }

  private func resumeAfterBungalowSheet() {
    showingConversation = false
    previous = nil
    window.makeFirstResponder(view)
    if window.isKeyWindow && NSApp.isActive { setRenderingPaused(false) }
  }

  private func showSocialSaveError(_ message: String) {
    socialSaveStatus.stringValue = message
    socialSaveStatus.isHidden = false
  }

  private func saveRelationships(retry: Bool = false) {
    let current = currentBungalowProfile
    guard let store = socialSave, current != savedProfile, retry || current != attemptedProfile else { return }
    attemptedProfile = current
    do {
      try store.writeProfile(current, replacing: savedProfile)
      savedProfile = current
      attemptedProfile = nil
      socialSaveStatus.isHidden = true
    } catch {
      showSocialSaveError("Bungalow changes couldn’t be saved. They stay in this session.")
    }
  }

  private func showTravelMap() {
    guard replay == nil, map == nil else { return }
    view.releaseLook()
    inset.isHidden = true
    let panel = TravelMapPanel(session:view.session, guidance:guidance,
      footways:view.session.isDenseCoast ? nil : CityFootways.shared,
      onClose:{ [weak self] in self?.closeTravelMap() },
      onPin:{ [weak self] target in self?.guidance = target })
    map = panel
    panel.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(panel)
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:12),
      panel.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-12),
      panel.topAnchor.constraint(equalTo:view.topAnchor,constant:12),
      panel.bottomAnchor.constraint(equalTo:view.bottomAnchor,constant:-12)])
    window.makeFirstResponder(panel)
    setRenderingPaused(true)
  }
  private func closeTravelMap() {
    map?.removeFromSuperview()
    map = nil
    previous = nil
    window.makeFirstResponder(view)
    if window.isKeyWindow { setRenderingPaused(false) }
  }
  func windowDidResignKey(_ note: Notification) {
    if replay != nil, replaySubmitted > 0, !replayFinished { failReplay("window lost focus") }
    pauseForFocusLoss()
  }
  func windowDidBecomeKey(_ note: Notification) {
    previous = nil
    setRenderingPaused(false)
  }
  func windowDidChangeOcclusionState(_ note: Notification) {
    if replay != nil, replaySubmitted > 0, !replayFinished,
       !window.occlusionState.contains(.visible) {
      failReplay("window was fully obscured")
    }
  }
  func windowDidChangeScreen(_ note: Notification) {
    if replay != nil, replaySubmitted > 0, !replayFinished { failReplay("window changed displays") }
    useMetalKitForResizing()
  }
  func windowWillStartLiveResize(_ note: Notification) {
    useMetalKitForResizing()
  }
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    useMetalKitForResizing()
  }
  func applicationDidResignActive(_ note: Notification) {
    if replay != nil, replaySubmitted > 0, !replayFinished { failReplay("app lost focus") }
    pauseForFocusLoss()
  }
  func applicationDidBecomeActive(_ note: Notification) {
    if window.isKeyWindow { setRenderingPaused(false) }
  }
  private func pauseForFocusLoss() {
    refreshBungalowAudio(paused: true)
    if capture != nil { startsPresentationSegment = true }
    view.releaseLook()
    previous = nil
    setRenderingPaused(true)
  }
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if replay != nil, !replayFinished { failReplay("window closed early") }
    invalidateDisplayLink()
    return true
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if replay != nil, !replayFinished { failReplay("app quit early") }
    invalidateDisplayLink()
    return .terminateNow
  }
  func windowWillClose(_ note: Notification) {
    renderer.discardGroundPreview()
    teaAudio.stop()
    saveRelationships(retry: true)
    if replay != nil, !replayFinished { failReplay("window closed early") }
    view.releaseLook()
    save()
    NSApp.terminate(nil)
  }
  func applicationWillTerminate(_ note: Notification) {
    renderer.discardGroundPreview()
    teaAudio.stop()
    refreshBungalowAudio(paused: true)
    if replay != nil, !replayFinished { failReplay("app quit early") }
    view.releaseLook()
    save()
  }
  private func showRenderingFailure() {
    pauseForFocusLoss()
    if map != nil { closeTravelMap() }
    if showingConversation, let sheet = window.attachedSheet {
      window.endSheet(sheet, returnCode: .cancel)
    }
    appearanceBackdrop.isHidden = true
    contextKeys.isHidden = true
    directions.isHidden = true
    inset.isHidden = true
    summary.stringValue = "Rendering stopped. The game is paused."
    hint.stringValue = "Press Esc to close the game, then reopen it."
    hint.isHidden = false
  }
  private func setRenderingPaused(_ requested: Bool) {
    let paused = view.frameHealth.shouldPause(requested: requested)
    if paused {
      renderer.discardGroundPreview()
      teaAudio.stop()
    }
    if let displayLink { displayLink.isPaused = paused }
    else { view.isPaused = paused }
  }
  private func invalidateDisplayLink() {
    let link = displayLink
    displayLink = nil
    link?.invalidate()
  }
  private func useMetalKitForResizing() {
    guard replay == nil, displayLink != nil else { return }
    // A resized pool can drop display-link presentations. Keep MetalKit in charge after a resize.
    invalidateDisplayLink()
    previous = nil
    if capture != nil { startsPresentationSegment = true }
    setRenderingPaused(!(window.isKeyWindow && NSApp.isActive))
  }
  func draw(in _: MTKView) {
    guard displayLink == nil else { return }
    renderFrame(timedByDisplayLink: false) { view.currentDrawable }
  }
  func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
    guard link === displayLink else { return }
    renderFrame(timedByDisplayLink: true) { update.drawable }
  }
  private func renderFrame(timedByDisplayLink: Bool, _ nextDrawable: () -> (any CAMetalDrawable)?) {
    guard !view.frameHealth.failed, map == nil, !showingConversation, window.isKeyWindow, replay.map({ replaySubmitted < $0.totalSubmissions }) ?? true else { return }
    if let replay {
      guard NSApp.isActive, window.occlusionState.contains(.visible), window.screen != nil else {
        return
      }
      if replayCommandFailed.withLock({ $0 }) { failReplay("a Metal command failed") }
      let frame = replay.frames[replaySubmitted % replay.frames.count]
      view.session = frame.session
      objective = frame.objective
    } else {
      let now = CACurrentMediaTime()
      let before = view.session.restartCount
      view.session.advance(min(0.1, max(0, now - (previous ?? now))))
      previous = now
      if view.session.restartCount != before {
        teaAudio.stop()
        objective.reset()
        guidance = nil
        drivingDirections = DrivingDirections()
      }
      if view.session.usesSurfaceAudio, recordURL == nil, !TeaStudy.capture, !idrisStart {
        teaAudio.update(view.session, active: NSApp.isActive && view.session.physicsFailure == nil)
      }
      if !view.session.isDenseCoast { objective.advance(view.session.scene) }
      takePendingBungalowPhoto()
    }
    let s = view.session
    let previousPreview = view.homeKeys?.preview
    view.homeKeys?.refresh(s)
    if let controls = view.homeKeys,
       previousPreview != controls.preview || CACurrentMediaTime() >= nextContextRefresh {
      saveRelationships()
      refreshBungalowAudio(paused: false)
      refreshHomeKeys(s,controls:controls)
      nextContextRefresh = CACurrentMediaTime() + 0.08
    }
    let observer = s.scene.controlledPose.position
    let atMarket = s.isDenseCoast && DenseCoast.neighborhood.contains(observer)
    let baseTitle =
      s.isDenseCoast ? coastHint(s, at: observer) :
      KavyaBungalow.isLayout(s.layout) ? "Explore Kavya’s bungalow and garden" :
      idrisStart && s.restartCount == 0 ? "Meet Idris at Sagar Harbour" :
      objective.stage == .visitRoom && !s.scene.driving
      ? "Enter Varsha Tea under the teal awning"
      : objective.stage == .visitRoom
        ? "Stop and return to Varsha Tea"
        : (objective.stage == .driveToMarker && !s.scene.driving
          ? "Return to the hatchback" : objective.instruction)
    let title = s.harbourTitle ?? baseTitle
    let help =
      s.scene.driving
      ? "\(s.scene.speed < -0.03 ? "R · " : "")\(Int((abs(s.scene.speed)*3.6).rounded())) km/h · W accelerate · S brake / reverse · A D steer"
      : "WASD move · " + (KavyaBungalow.isLayout(s.layout) ? "Hold L to jog · " : "") + "Option run · Shift sprint · C / Ctrl crouch · Z squat · "
        + (KavyaBungalow.isLayout(s.layout) ? "Space hop · Shift+Space high jump · J stretch · 6 bend · 7 backbend · 8 hands/knees" : "Space jump") + " · V view"
        + (s.photoCastEnabled ? " · Hold P phone" : "")
    let visitingCounter =
      !s.scene.driving && objective.stage == .driveToMarker
      && s.layout.interiors[DistrictLayout.bootstrapRoomIndex]?.bounds.contains(
        s.scene.player.position, margin: -0.3) == true
    let service =
      s.canServeTea && !s.offersDelivery
      ? (s.teaFill >= 1
        ? "Cutting chai ready · Hold G for counter view"
        : s.dispensing
          ? "Pouring chai · Hold F to fill · G counter view"
          : "Hold F to pour cutting chai · Hold G for counter view") : nil
    let contextAction = view.homeKeys == nil ? s.interaction.prompt : nil
    let boarding = s.transfer.map {
      $0.entering ? "Boarding the hatchback" : "Stepping out of the hatchback"
    }
    let spoken = s.eventTime > 0 && s.spokenLine ? s.event : nil
    let phone = s.photoCastEnabled && s.phoneIsHeld ? s.phoneReadout : nil
    let fallback = (s.eventTime > 0 ? s.event + "   ·   " : "")
      + (visitingCounter && s.teaFill < 1 && s.harbourRun.stage == .available
        ? (s.regionalMovement ? "The Last Launch · Find the copper tea urn and hold F, or return to your car"
          : "Try the copper tea urn, or return to the car") : title)
    let homeEvent = KavyaBungalow.isLayout(s.layout) && s.eventTime > 0 && !s.event.isEmpty ? s.event : nil
    let routineStatus = s.activeHomeAction.map { $0.activityStatus + ($0 == .swim ? " · WASD swim" : "") }
    let text = s.physicsFailure != nil ? "Physics paused · R to restart"
      : (s.visitShot?.caption ?? s.bungalowIntimate.scene?.caption
         ?? (s.bungalowPortraitTimer > 0 ? "Portrait in \(Int(ceil(s.bungalowPortraitTimer)))…" : nil) ?? homeEvent ?? routineStatus ?? boarding ?? spoken ?? phone ?? s.harbourAction ?? service ?? contextAction ?? fallback)
    summary.maximumNumberOfLines = s.bungalowIntimate.scene != nil || s.spokenLine ? 7 : 2
    if summary.stringValue != text { summary.stringValue = text }
    let landmark =
      s.layout.interiors[QuarterLandmarks.hospital]?.bounds.contains(
        s.scene.player.position, margin: -0.28) == true
      ? "Nira Hospital"
      : s.layout.interiors[QuarterLandmarks.tickets]?.bounds.contains(
        s.scene.player.position, margin: -0.28) == true ? "City Tickets" : RegionalAtlas.name(at: s.scene.driving ? s.scene.car.position : s.scene.player.position)
    let place = atMarket ? "Coastal Market" :
      KavyaBungalow.isLayout(s.layout) ? KavyaBungalow.place(at:s.scene.player.position) : (InhabitedRooms.at(observer)?.name ?? landmark)
    let controls =
      s.cityClock.display + " · " + place + " · "
      + (boarding == nil ? help : "Mouse to look")
      + (view.captured ? " · Esc release" : " · Click street to look") + " · R reset"
    if s.scene.driving && guidance?.destination.id == TravelDestination.parkedCarID { guidance = nil }
    if !s.scene.driving { guidance?.update(at:observer) }
    let roadStop = guidance?.destination ?? s.harbourStop
    let usesRoad = s.regionalMovement && !s.isDenseCoast && s.scene.driving
      && roadStop?.id.hasPrefix("stop/") == true
    drivingDirections.track(s.scene.car, to: usesRoad ? roadStop : nil)
    if inset.superview != nil {
      let showInset = s.scene.driving && map == nil && view.bounds.width >= 760 && view.bounds.height >= 510
      inset.track(s.scene.car,speed:s.scene.speed,directions:drivingDirections,buildings:s.layout.buildings,
                  visible:showInset,time:CACurrentMediaTime())
    }
    let selectedHint = guidance?.hint(at:observer,driving:s.scene.driving)
    let missionAtQuay = s.prioritizesQuay(over: guidance?.destination)
    let routeHint = KavyaBungalow.isLayout(s.layout)
      ? (s.visitShot == nil ? (s.teaObjective ?? "") : "")
      : (drivingDirections.hint(s.scene.car) ?? (missionAtQuay ? nil : selectedHint) ?? s.harbourBearing ?? "")
    if directions.stringValue != routeHint { directions.stringValue = routeHint }
    directions.isHidden = routeHint.isEmpty
    let visibleHint = replay == nil ? controls + (KavyaBungalow.isLayout(s.layout) ? " · H controls" : " · M map") : "4K presentation replay · " + s.cityClock.display
    hint.isHidden = s.visitShot != nil
    if hint.stringValue != visibleHint { hint.stringValue = visibleHint }
    guard slots.wait(timeout: .now()) == .success else { return }
    guard !view.frameHealth.failed, let drawable = nextDrawable(), let command = renderer.queue.makeCommandBuffer()
    else {
      slots.signal()
      return
    }
    if replay != nil,
       (drawable.texture.width != QuarterPresentationReplay.width
        || drawable.texture.height != QuarterPresentationReplay.height) {
      // MetalKit can lend a drawable allocated during the initial window layout.
      // Start the first warm-up step only once the requested pool is available.
      if replaySubmitted == 0 {
        slots.signal()
        view.drawableSize = CGSize(width: QuarterPresentationReplay.width, height: QuarterPresentationReplay.height)
        return
      }
      failReplay("drawable size changed from 3840 × 2160 to \(drawable.texture.width) × \(drawable.texture.height) after \(replaySubmitted) submissions")
    }
    if requestMetal4, metal4?.width != drawable.texture.width || metal4?.height != drawable.texture.height {
      metal4 = try? RegionalReconstruction(device:renderer.device,width:drawable.texture.width,
                                           height:drawable.texture.height,useTemporal:false)
      if metal4 == nil {
        requestMetal4 = false
        print("Metal 4 spatial unavailable, retaining native rendering")
      }
    }
    if driveTemporal && s.scene.driving {
      if driveHistory?.width != drawable.texture.width || driveHistory?.height != drawable.texture.height {
        driveHistory = try? RegionalReconstruction(device:renderer.device,width:drawable.texture.width,
                                                  height:drawable.texture.height,useTemporal:true)
        driveHistory?.vehicleMotion = true
        if driveHistory == nil { driveTemporal = false }
      }
    } else { driveHistory = nil }
    let spatial = resolution?.select(drawable.texture)
    do { try renderer.encode(s, into: drawable.texture, command: command, upscale: spatial, reconstruction: driveHistory ?? metal4, detail: resolution?.tier ?? .full, observation:view.homeKeys?.preview.flatMap { preview in
      s.homeAppearanceView(preview,viewportWidth:Float(view.bounds.width),viewportHeight:Float(view.bounds.height),
                           panelWidth:267)
    }, accumulateTea: replay == nil && recordURL == nil,
      allowRegionalBloom:resolution?.allowsBloom ?? false) } catch {
      slots.signal()
      if case Metal4FrameScheduler.Failure.busy = error { return }
      if renderer.useMetal4Scene {
        let lastSubmission = submissionNumber
        presentedNumber.withLock { $0 = lastSubmission }
        renderer.useMetal4Scene = false
        driveHistory = nil
        metal4 = nil
        requestMetal4 = false
        print("Metal 4 scene stopped, retrying next frame with ordinary draws · \(error)")
        return
      }
      if driveHistory != nil {
        driveTemporal = false
        driveHistory = nil
        print("Vehicle temporal failed, returning to native on a fresh frame · \(error)")
        return
      }
      if metal4 != nil {
        requestMetal4 = false
        metal4 = nil
        print("Metal 4 spatial stopped, returning to native on a fresh frame · \(error)")
        return
      }
      if spatial != nil {
        resolution?.abandon()
        return
      }
      if replay != nil { failReplay("rendering stopped: \(error)") }
      if view.frameHealth.recordCompletion(success: false) { showRenderingFailure() }
      return
    }
    // A peer can fail while waiting for the drawable or encoding this frame.
    // Scheduled Metal 4 work has its own completion and retirement path.
    if renderer.submittedFrame == nil, view.frameHealth.failed {
      resolution?.abandon()
      slots.signal()
      return
    }
    if let replay, replaySubmitted == replay.frames.count, capture == nil {
      capture = NativePresentationCapture(device: renderer.device)
    }
    if let capture {
      capture.observe(drawable, startsSegment: startsPresentationSegment)
      startsPresentationSegment = false
    }
    let semaphore = slots
    if let frame = renderer.submittedFrame {
      submissionNumber &+= 1
      let number = submissionNumber
      let latest = presentedNumber
      let output = Presentation(drawable)
      frame.notify(on: .main) { success in
        defer { semaphore.signal() }
        guard success else { return }
        latest.withLock {
          if number > $0 {
            $0 = number
            output.drawable.present()
          }
        }
      }
      command.commit()
      resolution?.submitted(command)
      return
    }
    if replay != nil {
      let commands = replayCommands
      let failed = replayCommandFailed
      commands.enter()
      command.addCompletedHandler { buffer in
        if buffer.status != .completed { failed.withLock { $0 = true } }
        commands.leave()
        semaphore.signal()
      }
    } else {
      let health = view.frameHealth
      command.addCompletedHandler { [weak self] buffer in
        let firstFailure = health.recordCompletion(success: buffer.status == .completed)
        semaphore.signal()
        if firstFailure {
          DispatchQueue.main.async { [weak self] in self?.showRenderingFailure() }
        }
      }
    }
    if timedByDisplayLink {
      command.commit()
      resolution?.submitted(command)
      command.waitUntilScheduled()
      drawable.present()
    } else {
      command.present(drawable)
      command.commit()
      resolution?.submitted(command)
    }
    if let replay {
      replaySubmitted += 1
      if replaySubmitted == replay.totalSubmissions {
        setRenderingPaused(true)
        finishReplay(replay, deadline: .now() + .seconds(2))
      }
    }
  }
  private func finishReplay(_ replay: QuarterPresentationReplay, deadline: DispatchTime) {
    guard let capture, let recordURL else { failReplay("capture was not started") }
    let gpuDrained = replayCommands.wait(timeout: .now()) == .success
    if (!gpuDrained || capture.pendingCallbacks > 0), DispatchTime.now() < deadline {
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(20)) { [weak self] in
        self?.finishReplay(replay, deadline: deadline)
      }
      return
    }
    guard gpuDrained else { failReplay("Metal commands did not complete") }
    guard !replayCommandFailed.withLock({ $0 }) else { failReplay("a Metal command failed") }
    guard let report = capture.finish() else { failReplay("capture was already closed") }
    print(report.summary)
    guard report.isCompleteAtFixedSize, report.intervalCount == replay.recordedSubmissions - 1 else {
      failReplay("presentation data is incomplete")
    }
    do { try report.writeIntervals(to: recordURL) } catch {
      failReplay("could not save presentation capture: \(error)")
    }
    replayFinished = true
    // Invalidate before AppKit tears down the window and its backing layer.
    invalidateDisplayLink()
    print("Completed one warm-up lap and \(QuarterPresentationReplay.recordedLaps) recorded laps.")
    NSApp.terminate(nil)
  }

  private func failReplay(_ reason: String) -> Never {
    setRenderingPaused(true)
    view.releaseLook()
    if let report = capture?.finish() { print(report.summary) }
    FileHandle.standardError.write(Data("4K presentation replay failed: \(reason)\n".utf8))
    exit(1)
  }
  private func coastHint(_ session: QuarterSession, at position: SIMD2<Float>) -> String {
    if !session.playableBounds.contains(position, margin: -5) {
      return "Coast boundary · Turn back toward the district"
    }
    if session.scene.driving { return "Explore the coast · Stop and press E to get out" }
    return "Explore the coast · M to find the market or your hatchback"
  }
  private func save() {
    guard let recordURL, let report = capture?.finish() else { return }
    guard !view.frameHealth.failed else {
      FileHandle.standardError.write(Data("Presentation capture discarded after a rendering failure.\n".utf8))
      return
    }
    print(report.summary)
    do {
      try report.writeIntervals(to: recordURL)
    } catch {
      FileHandle.standardError.write(Data("Presentation capture failed: \(error)\n".utf8))
    }
  }
}

@MainActor
private final class BungalowEveningSelection: NSObject {
  let choices: [BungalowEveningChoice]
  let text: NSTextField

  init(choices: [BungalowEveningChoice], text: NSTextField) {
    self.choices = choices
    self.text = text
  }

  func update(_ sender: NSPopUpButton) {
    guard let index = sender.selectedItem?.representedObject as? Int,
          choices.indices.contains(index) else { text.isEnabled = false; return }
    let choice = choices[index]
    text.stringValue = choice.initialText
    text.placeholderString = choice.textPrompt
    text.isEnabled = choice.textPrompt != nil
  }

  @objc func changed(_ sender: NSPopUpButton) {
    update(sender)
    if text.isEnabled { text.window?.makeFirstResponder(text) }
  }
}

@MainActor
private final class BungalowConversationSelection: NSObject {
  let text: NSTextField
  let customIndex: Int

  init(text: NSTextField, customIndex: Int) {
    self.text = text
    self.customIndex = customIndex
  }

  @objc func changed(_ sender: NSPopUpButton) {
    text.isEnabled = sender.indexOfSelectedItem == customIndex
    if text.isEnabled { text.window?.makeFirstResponder(text) }
  }
}

@MainActor
enum QuarterPlayWindow {
  static func run(
    renderer: QuarterPlayRenderer, layout: StreetLayout, room: StreetInterior, output: URL?,
    replay: QuarterPresentationReplay? = nil, initialSession: QuarterSession? = nil
  ) {
    let app = NSApplication.shared
    let host = QuarterPlayHost(renderer, layout: layout, room: room, output: output,
                               replay: replay, initialSession: initialSession)
    app.setActivationPolicy(.regular)
    app.delegate = host
    withExtendedLifetime(host) { app.run() }
  }
}
