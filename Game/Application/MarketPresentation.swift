import AegisCore
import AegisPlatform
import AppKit
import Darwin
import Metal
import MonsoonWorld
import QuartzCore
import simd

/// One fresh walk per direction. Both the offscreen survey and the optional
/// presented run check the camera actually used by the renderer.
struct MarketCrossing {
  enum Failure: Error { case geometry, motion, incomplete }
  let east: Bool
  private(set) var walk: QuarterSession
  private(set) var anchors: [Int] = []
  private var previousEye: V3?
  private var previousX: Float
  private var samples = 0
  private(set) var maxEyeStep: Float = 0

  init(_ layout: StreetLayout, east: Bool) {
    self.east = east
    previousX = east ? 1199.55 : 1200.45
    walk = QuarterSession(layout)
    walk.scene.player.position = [previousX,283]
    let heading: Float = east ? .pi/2 : -.pi/2
    walk.look(dx: (heading-walk.yaw)/0.0028, dy: 0)
    walk.input.key(13, pressed: true)
  }

  mutating func advance() {
    let ticks = samples == 0 ? 1 : (samples == 10 ? 3 : 4)
    for _ in 0..<ticks { walk.advance(StreetSimulation.fixedStep) }
  }

  mutating func check(anchor: SIMD2<Int>?, eye: V3?) throws {
    let p = walk.scene.player.position
    let y = QuarterSession.floor(at: p)
    guard let anchor, let eye, anchor.y == 16, anchor.x == (p.x < 1200 ? 20 : 21),
          RegionalAtlas.passable(p, radius: 0.25), y.isFinite,
          let player = WorldPosition(meters: [Double(p.x),Double(y),Double(p.y)]),
          let camera = WorldPosition(meters: SIMD3<Double>(eye)),
          let origin = WorldPosition(meters: [Double(anchor.x*200-3000),0,200])
    else { throw Failure.geometry }
    for point in [player,camera] {
      guard point.relative(to: origin, maximumAxisOffsetMeters: .nan) == nil,
            let offset = point.relative(to: origin, maximumAxisOffsetMeters: 256),
            let restored = origin.offset(by: SIMD3<Double>(offset)),
            simd_distance(restored.meters, point.meters) <= 0.001 else { throw Failure.geometry }
    }
    let travel = (p.x - previousX) * (east ? 1 : -1)
    let delta = simd_distance(previousEye ?? eye,eye)
    guard (0...0.4).contains(travel), delta <= 0.6 else { throw Failure.motion }
    maxEyeStep = max(maxEyeStep, delta)
    previousEye = eye
    previousX = p.x
    if anchors.last != anchor.x { anchors.append(anchor.x) }
    samples += 1
  }

  func finish() throws {
    guard samples == 11, anchors == (east ? [20,21] : [21,20]) else { throw Failure.incomplete }
    print("Market streaming anchors", anchors, "max camera step", maxEyeStep)
  }
}

/// Explicit regional survey only. Renderer submission stays serial. Only the
/// display callback may overlap the next benchmark draw. This is a presentation
/// diagnostic, not a measurement of the interactive scheduler's throughput.
@MainActor
enum MarketPresentation {
  private enum Failure: Error {
    case unavailable, hidden, focusChanged, awaitingVisibility, occluded, timedOut, invalidDrawable, gpu, incomplete
  }

  private final class Preview: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
  }

  final class Stamp: @unchecked Sendable {
    private let lock = NSLock()
    private var time: Double?
    func record(_ value: Double) { lock.withLock { time = value } }
    var value: Double? { lock.withLock { time } }
  }

  // Submit one fixed neutral clear during layer attachment. Its callback can
  // report zero. Never retry or substitute it for a measured scene drawable.
  static func prime(_ layer: CAMetalLayer, queue: MTLCommandQueue, deadline: Double,
                    pump: () throws -> Void) throws -> Double {
    CATransaction.flush()
    try pump()
    guard deadline - CACurrentMediaTime() > 1 else { throw Failure.timedOut }
    return try autoreleasepool {
      guard let drawable = layer.nextDrawable() else { throw Failure.invalidDrawable }
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = drawable.texture
      pass.colorAttachments[0].loadAction = .clear
      pass.colorAttachments[0].storeAction = .store
      pass.colorAttachments[0].clearColor = MTLClearColorMake(0.04, 0.05, 0.06, 1)
      guard let command = queue.makeCommandBuffer(),
            let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw Failure.gpu }
      encoder.endEncoding()
      let stamp = Stamp()
      drawable.addPresentedHandler { stamp.record($0.presentedTime) }
      command.present(drawable)
      command.commit()
      while command.status != .completed || stamp.value == nil {
        guard command.status != .error else { throw Failure.gpu }
        try pump()
      }
      guard let time = stamp.value, time.isFinite, time >= 0 else { throw Failure.incomplete }
      return time
    }
  }

  static func benchmarkDuration(_ value: String?) throws -> Double? {
    switch value {
    case nil: return nil
    case "15": return 15
    case "1800": return 1800
    case "7200": return 7200
    default: throw Failure.unavailable
    }
  }

  static func residentBytes() throws -> UInt64 {
    var info = mach_task_basic_info()
    let capacity = MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.stride
    var count = mach_msg_type_number_t(capacity)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
        task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
      }
    }
    guard result == KERN_SUCCESS, Int(count) == capacity, info.resident_size > 0
    else { throw Failure.incomplete }
    return info.resident_size
  }

  struct Lap: Encodable {
    let lap: Int
    let timestamps: [Double]
    let residentBytes: UInt64
    let gpuBytes: Int

    func line(after previous: Double) throws -> Data {
      guard lap > 0, timestamps.count == 22, residentBytes > 0, gpuBytes > 0,
            previous >= 0, timestamps[0] > previous, timestamps.allSatisfy({ $0.isFinite }),
            zip(timestamps, timestamps.dropFirst()).allSatisfy({ $0 < $1 })
      else { throw Failure.incomplete }
      var bytes = try JSONEncoder().encode(self)
      bytes.append(10)
      return bytes
    }
  }

  static func presentationDepth(_ value: String?, benchmark: Bool) throws -> Int {
    switch value {
    case nil, "1": return 1
    case "2" where benchmark: return 2
    default: throw Failure.unavailable
    }
  }

  private struct LegTiming {
    var encodeSeconds = 0.0
    var commandGPUSeconds = 0.0
    var gpuSamples = 0
    var callbackWaitSeconds = 0.0
  }

  static func run(renderer: QuarterPlayRenderer, layout: StreetLayout, output: URL) throws {
    let environment = ProcessInfo.processInfo.environment
    guard environment["MR_MARKET_PRESENTATION"] == "1",
          environment["MR_MARKET_WALK"] == "1",
          RegionalAtlas.CoastMarket.detailed, layout.footprint == RegionalAtlas.bounds
    else { throw Failure.unavailable }

    let duration = try benchmarkDuration(environment["MR_MARKET_BENCHMARK_SECONDS"])
    let depth = try presentationDepth(environment["MR_MARKET_INFLIGHT"], benchmark: duration != nil)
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

    let frames = 22
    var deadline = CACurrentMediaTime() + 4.6
    var attached = false
    func checkWindow() throws {
      guard CACurrentMediaTime() < deadline else { throw Failure.timedOut }
      guard panel.isVisible, panel.screen != nil else { throw Failure.hidden }
      guard !panel.isKeyWindow, !panel.isMainWindow else { throw Failure.focusChanged }
      if duration != nil, attached, !panel.occlusionState.contains(.visible) { throw Failure.occluded }
    }
    func pump() throws {
      // This accessory runs without NSApplication.run(). Dispatch only AppKit
      // notifications so window state can settle without handling input.
      if duration != nil {
        for _ in 0..<16 {
          guard let event = app.nextEvent(matching: .appKitDefined, until: .distantPast,
                                          inMode: .default, dequeue: true) else { break }
          app.sendEvent(event)
          try checkWindow()
        }
      }
      try checkWindow()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
    }
    let log = output.appendingPathComponent("market-sessions.jsonl")
    if duration != nil { try Data().write(to: log, options: .withoutOverwriting) }
    let stream = duration == nil ? nil : try FileHandle(forWritingTo: log)
    defer { panel.orderOut(nil) }
    panel.orderFrontRegardless()
    let startup = try prime(layer, queue: renderer.queue, deadline: deadline, pump: pump)
    if duration != nil {
      let visibilityLimit = min(deadline, CACurrentMediaTime() + 1)
      while !panel.occlusionState.contains(.visible) {
        guard CACurrentMediaTime() < visibilityLimit else { throw Failure.awaitingVisibility }
        try pump()
      }
    }
    attached = true
    var previous = 0.0
    var first: Double?
    var lap = 0
    func measure() throws {
      let capture = NativePresentationCapture(device: renderer.device)
      var times = [Double]()
      var crossing = MarketCrossing(layout, east: true)
      var pending = [Stamp]()
      var legs = [LegTiming(), LegTiming()]
      func joinOldest() throws {
        let start = CACurrentMediaTime()
        let leg = times.count / 11
        let stamp = pending.removeFirst()
        // Keep one identity per submission even when callbacks arrive out of order.
        // The platform capture registers a second callback per drawable. Bound its
        // backlog too, and drain both channels before finishing the lap.
        while capture.pendingCallbacks > pending.count || stamp.value == nil { try pump() }
        if duration == nil { print("Market presented", times.count + 1, stamp.value ?? -1) }
        guard let time = stamp.value else { throw Failure.incomplete }
        times.append(time)
        legs[leg].callbackWaitSeconds += CACurrentMediaTime() - start
      }
      let result = Result<Void, Error> {
        for index in 0..<frames {
          if index == 11 {
            try crossing.finish()
            crossing = MarketCrossing(layout, east: false)
          }
          try autoreleasepool {
            try checkWindow()
            // Leave time for CAMetalLayer's drawable acquisition timeout.
            guard deadline - CACurrentMediaTime() > 1 else { throw Failure.timedOut }
            crossing.advance()
            guard let drawable = layer.nextDrawable(), drawable.texture.width == 1024,
                  drawable.texture.height == 576 else { throw Failure.invalidDrawable }
            guard let command = renderer.queue.makeCommandBuffer() else { throw Failure.gpu }
            let encodeStart = CACurrentMediaTime()
            try renderer.encode(crossing.walk, into: drawable.texture, command: command)
            legs[index / 11].encodeSeconds += CACurrentMediaTime() - encodeStart
            try crossing.check(anchor: renderer.sectorAnchor, eye: renderer.encodedEye)
            let frame = renderer.submittedFrame
            try checkWindow()
            let stamp = Stamp()
            drawable.addPresentedHandler { stamp.record($0.presentedTime) }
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
            // No command, renderer target or upload slot is shared across GPU work.
            // Metal 4 upstream work is excluded from this command-only diagnostic.
            if duration != nil, command.gpuStartTime > 0, command.gpuEndTime > command.gpuStartTime {
              legs[index / 11].commandGPUSeconds += command.gpuEndTime - command.gpuStartTime
              legs[index / 11].gpuSamples += 1
            }
            pending.append(stamp)
            if pending.count == depth { try joinOldest() }
          }
        }
        while !pending.isEmpty { try joinOldest() }
      }
      guard let report = capture.finish() else { throw Failure.incomplete }
      if duration == nil {
        let summary = """
        Startup clear timestamp (unmeasured): \(String(describing: startup))
        Coastal market follow camera, two 40-tick sector crossings, \(renderer.device.name).
        Metal 4 scene \(renderer.useMetal4Scene), scheduled \(renderer.schedulesScene).
        \(times.count)/\(frames) GPU completions with callback.
        \(report.summary)
        """
        print(summary)
        try Data(summary.utf8).write(to: output.appendingPathComponent("market-presentation.txt"),
                                      options: .withoutOverwriting)
      }
      try result.get()
      try crossing.finish()
      guard times.count == frames, report.isCompleteAtFixedSize,
            report.intervalCount == frames - 1 else { throw Failure.incomplete }
      if let stream {
        try checkWindow()
        let sample = Lap(lap: lap, timestamps: times, residentBytes: try residentBytes(),
                         gpuBytes: renderer.device.currentAllocatedSize)
        try stream.write(contentsOf: sample.line(after: previous))
        for (leg, timing) in legs.enumerated() {
          print("Market lap", lap, leg == 0 ? "east" : "west", "depth", depth,
                "encodeWallMS", timing.encodeSeconds * 1000,
                "commandGPUMS", timing.commandGPUSeconds * 1000, "gpuSamples", timing.gpuSamples,
                "callbackWaitMS", timing.callbackWaitSeconds * 1000)
        }
        first = first ?? times[0]
        previous = times[frames - 1]
      } else {
        try report.writeIntervals(to: output.appendingPathComponent("market-presentation-ms.txt"))
      }
    }
    guard let duration, let stream else { return try measure() }
    print("Market startup clear timestamp (unmeasured)", startup)
    let watchdog = CACurrentMediaTime() + duration + 20
    repeat {
      lap += 1
      deadline = min(watchdog, CACurrentMediaTime() + 10)
      try autoreleasepool { try measure() }
    } while previous - (first ?? previous) < duration
    try stream.synchronize()
    try stream.close()
    print("Market completed laps", lap, "presented seconds", previous - (first ?? previous))
  }
}
