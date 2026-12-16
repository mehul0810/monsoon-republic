import AegisCore
import AegisPlatform
import AppKit
import Metal
import MonsoonWorld
import QuartzCore

/// Explicit regional survey only. One outstanding frame keeps each callback
/// attributable to its command and simulation step. This is a presentation
/// diagnostic, not a measurement of the interactive scheduler's throughput.
@MainActor
enum MarketPresentation {
  private enum Failure: Error {
    case unavailable, lostWindow, timedOut, invalidDrawable, gpu, incomplete
  }

  private final class Preview: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
  }

  static func run(renderer: QuarterPlayRenderer, layout: StreetLayout, output: URL) throws {
    let environment = ProcessInfo.processInfo.environment
    guard environment["MR_MARKET_PRESENTATION"] == "1",
          environment["MR_MARKET_WALK"] == "1",
          RegionalAtlas.CoastMarket.detailed, layout.footprint == RegionalAtlas.bounds
    else { throw Failure.unavailable }

    let app = NSApplication.shared
    guard !app.isRunning, app.setActivationPolicy(.accessory),
          let screen = NSScreen.main else { throw Failure.unavailable }
    let area = screen.visibleFrame
    let bounds = NSRect(x: area.maxX - 364, y: area.minY + 12, width: 352, height: 198)
    guard area.contains(bounds) else { throw Failure.unavailable }
    let panel = Preview(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.hasShadow = false
    panel.animationBehavior = .none
    panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
    let layer = CAMetalLayer()
    layer.device = renderer.device
    layer.pixelFormat = .bgra8Unorm_srgb
    layer.framebufferOnly = true
    layer.displaySyncEnabled = true
    layer.allowsNextDrawableTimeout = true
    let view = NSView(frame: NSRect(origin: .zero, size: bounds.size))
    view.layer = layer
    view.wantsLayer = true
    panel.contentView = view
    layer.drawableSize = CGSize(width: 1024, height: 576)

    let capture = NativePresentationCapture(device: renderer.device)
    var walk = QuarterSession(layout)
    walk.scene.player.position = [1157, 283]
    walk.look(dx: (Float.pi / 2 - walk.yaw) / 0.0028, dy: 0)
    walk.input.key(13, pressed: true)
    let frames = 30
    var completed = 0
    let deadline = CACurrentMediaTime() + 4.6
    func checkWindow() throws {
      guard CACurrentMediaTime() < deadline else { throw Failure.timedOut }
      guard panel.isVisible, !panel.isKeyWindow, !panel.isMainWindow else { throw Failure.lostWindow }
    }
    func pump() throws {
      try checkWindow()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
    }
    let result = Result<Void, Error> {
      defer { panel.orderOut(nil) }
      panel.orderFrontRegardless()
      CATransaction.flush()
      for _ in 0..<frames {
        try autoreleasepool {
          try checkWindow()
          // Leave time for CAMetalLayer's drawable acquisition timeout.
          guard deadline - CACurrentMediaTime() > 1 else { throw Failure.timedOut }
          for _ in 0..<2 { walk.advance(StreetSimulation.fixedStep) }
          guard let drawable = layer.nextDrawable(), drawable.texture.width == 1024,
                drawable.texture.height == 576 else { throw Failure.invalidDrawable }
          guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
          try renderer.encode(walk, into: drawable.texture, command: command)
          let frame = renderer.submittedFrame
          try checkWindow()
          capture.observe(drawable)
          if frame == nil { command.present(drawable) }
          command.commit()
          while command.status != .completed {
            guard command.status != .error else { throw Failure.gpu }
            try pump()
          }
          if let frame {
            // The final output alone cannot attest to upstream Metal 4 work.
            let remaining = deadline - CACurrentMediaTime()
            guard remaining > 0, frame.waitForCompletion(timeout: .now() + remaining)
            else { throw Failure.gpu }
            try checkWindow()
            drawable.present()
          }
          while capture.pendingCallbacks > 0 { try pump() }
          completed += 1
        }
      }
    }
    guard let report = capture.finish() else { throw Failure.incomplete }
    let distance = walk.scene.player.position.x - 1157
    let summary = """
    Coastal market follow camera, two fixed ticks per submission, \(renderer.device.name).
    Metal 4 scene \(renderer.useMetal4Scene), scheduled \(renderer.schedulesScene).
    \(completed)/\(frames) GPU completions with callback, \(distance) metres walked.
    \(report.summary)
    """
    print(summary)
    try Data(summary.utf8).write(to: output.appendingPathComponent("market-presentation.txt"),
                                  options: .withoutOverwriting)
    try result.get()
    guard completed == frames, distance > 0.4, report.isCompleteAtFixedSize,
          report.intervalCount == frames - 1 else { throw Failure.incomplete }
    try report.writeIntervals(to: output.appendingPathComponent("market-presentation-ms.txt"))
  }
}
