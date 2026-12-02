import AppKit
import AVFoundation
import Foundation

/// Local synthesized sounds keep the bungalow's music available offline.
/// The cricket is a fictional radio match and uses the platform's speech voice.
@MainActor
final class BungalowSoloAudio {
  private var sound: NSSound?
  private let speech = AVSpeechSynthesizer()
  private var previousTrack: BungalowSoloEvening.Audio = .off
  private var previousBall = -1
  private var paused = false
  private var samples: [BungalowSoloEvening.Audio: Data] = [:]

  /// Call from the window host after simulation advances and on focus changes.
  /// A nil sound device is reported by returning false.
  @discardableResult
  func update(_ track: BungalowSoloEvening.Audio, volume: Int, ball: Int,
              paused shouldPause: Bool) -> Bool {
    guard (0...3).contains(volume), BungalowSoloEvening.cricketCommentary.indices.contains(ball) else { return false }
    if shouldPause {
      if !paused {
        sound?.stop()
        speech.stopSpeaking(at:.immediate)
      }
      paused = true
      return true
    }
    let restarting = paused || previousTrack != track
    paused = false
    if restarting {
      sound?.stop()
      speech.stopSpeaking(at:.immediate)
      sound = nil
      previousTrack = track
      previousBall = -1
      if track != .off {
        let data = samples[track] ?? Self.wave(for: track)
        samples[track] = data
        guard let next = NSSound(data:data) else { previousTrack = .off; return false }
        next.loops = true
        next.volume = Float(volume) / 3 * 0.3
        guard next.play() else { previousTrack = .off; return false }
        sound = next
      }
    }
    sound?.volume = Float(volume) / 3 * 0.3
    if track == .cricket && ball != previousBall {
      previousBall = ball
      if volume > 0 {
        let sentence = AVSpeechUtterance(string:BungalowSoloEvening.cricketCommentary[ball])
        sentence.volume = Float(volume) / 3 * 0.5
        sentence.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        speech.speak(sentence)
      }
    }
    return true
  }

  /// A short generated PCM loop. Both soundtracks are composed locally and
  /// contain no downloaded music or recordings.
  static func wave(for track: BungalowSoloEvening.Audio) -> Data {
    let rate = 22_050
    let seconds = 8
    let count = rate * seconds
    let frequencies: [Double] = [220, 261.626, 329.628, 392, 329.628, 261.626, 246.942, 196]
    var payload = Data(capacity:count * 2)
    var noise: UInt32 = 0x1a2b3c4d
    for frame in 0..<count {
      let t = Double(frame) / Double(rate)
      let sample: Double
      switch track {
      case .record:
        let note = frequencies[(frame / (rate / 2)) % frequencies.count]
        let beat = (frame % (rate / 2))
        let fade = min(1.0, Double(beat) / 180) * min(1.0, Double(rate / 2 - beat) / 1000)
        sample = (sin(2 * .pi * note * t) + 0.20 * sin(2 * .pi * note * 2 * t)) * fade * 0.25
      case .cricket:
        noise = 1664525 &* noise &+ 1013904223
        sample = (Double(Int(noise >> 16) - 32768) / 32768) * 0.04
      case .off:
        sample = 0
      }
      let value = Int16(max(-1, min(1,sample)) * Double(Int16.max))
      var little = value.littleEndian
      withUnsafeBytes(of:&little) { payload.append(contentsOf:$0) }
    }
    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      var little = value.littleEndian
      withUnsafeBytes(of:&little) { data.append(contentsOf:$0) }
    }
    data.append(contentsOf:Array("RIFF".utf8))
    append(UInt32(36 + payload.count))
    data.append(contentsOf:Array("WAVEfmt ".utf8))
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(rate))
    append(UInt32(rate * 2))
    append(UInt16(2))
    append(UInt16(16))
    data.append(contentsOf:Array("data".utf8))
    append(UInt32(payload.count))
    data.append(payload)
    return data
  }
}
