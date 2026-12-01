import Foundation

/// One repeatable monsoon shower. The road stays wet after the falling rain clears.
struct QuarterWeather {
  private(set) var seconds: Float = 0
  mutating func advance(_ dt: Float) {
    guard dt.isFinite, dt > 0 else { return }
    seconds = (seconds + dt).truncatingRemainder(dividingBy: 180)
  }
  private func ramp(_ start: Float, _ end: Float) -> Float {
    let t = max(0, min(1, (seconds - start) / (end - start)))
    return t * t * (3 - 2 * t)
  }
  var rain: Float { ramp(15, 41) * (1 - ramp(76, 99)) }
  var cover: Float { ramp(1, 28) * (1 - ramp(89, 130)) }
  var wetness: Float { ramp(18, 58) * (1 - ramp(97, 174)) }
}
