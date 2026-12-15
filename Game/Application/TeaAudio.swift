import AVFoundation

/// No render-thread callbacks into gameplay. The output consumes complete
/// blocks at its own rate, leaving synthesis and queue ownership on the host.
@MainActor
protocol TeaAudioOutput: AnyObject {
  func enqueue(_ block: [Int16], consumed: @escaping @MainActor @Sendable () -> Void) -> Bool
  func play() -> Bool
  func stop()
}

@MainActor
private final class TeaSpeaker: TeaAudioOutput {
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private let format: AVAudioFormat

  init?() {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(TeaSound.rate), channels: 2),
          engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 else { return nil }
    self.format = format
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
    do { try engine.start() } catch { return nil }
  }

  func enqueue(_ block: [Int16], consumed: @escaping @MainActor @Sendable () -> Void) -> Bool {
    let count = TeaSound.rate / 60
    guard engine.isRunning, block.count == 2 * count,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
          let channels = buffer.floatChannelData else { return false }
    buffer.frameLength = buffer.frameCapacity
    for i in 0..<count {
      channels[0][i] = Float(block[2*i]) / 32768
      channels[1][i] = Float(block[2*i+1]) / 32768
    }
    player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { @Sendable _ in
      Task { @MainActor in consumed() }
    }
    return true
  }

  func play() -> Bool {
    guard engine.isRunning else { return false }
    if !player.isPlaying { player.play() }
    return true
  }

  func stop() {
    player.stop()
    engine.stop()
  }
}

@MainActor
final class TeaAudio {
  // Up to 83 ms in flight. After a stall, render the latest listener state
  // instead of generating a backlog of sounds from previous positions.
  static let limit = 5
  private let make: () -> (any TeaAudioOutput)?
  private var output: (any TeaAudioOutput)?
  private var mixer = TeaSound()
  private var generation: UInt64 = 0
  private var pending = 0
  private var failed = false

  init(make: @escaping () -> (any TeaAudioOutput)? = { TeaSpeaker() }) {
    self.make = make
  }

  func stop() {
    generation &+= 1
    output?.stop()
    output = nil
    pending = 0
    mixer = TeaSound()
    failed = false
  }

  private func silence() {
    stop()
    failed = true // Retry only on restart or focus recovery.
    print("Tea audio unavailable. Continuing silently.")
  }

  func update(_ session: QuarterSession, active: Bool) {
    guard active else { stop(); return }
    guard !failed else { return }
    if output == nil { output = make() }
    guard let output else { silence(); return }
    for _ in pending..<Self.limit {
      guard let block = try? mixer.block(session) else { silence(); return }
      pending += 1
      guard output.enqueue(block, consumed: { [weak self, generation] in
        guard let self, self.generation == generation else { return }
        self.pending -= 1
      }) else { silence(); return }
    }
    if !output.play() { silence() }
  }
}
