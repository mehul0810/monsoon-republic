import AegisCore
import simd

extension AvenueLife {
  /// Bounded camera-near road response. Select the nearest visible cars
  /// without sorting the population or allocating storage on a render pass.
  func contactFrames(from observer: SIMD2<Float>, eye: SIMD2<Float>) -> simd_float4x4 {
    var frames = simd_float4x4(diagonal:.zero)
    guard isRegional else { return frames }
    var distances = V4(repeating:36*36)
    for car in cars where visible(car,from:observer) {
      var distance = simd_distance_squared(car.position,eye)
      guard distance<distances.w else { continue }
      let f = car.forward
      var row = V4(car.position.x,car.position.y,f.x,f.y)
      for i in 0..<4 where distance<distances[i] {
        let old = frames[i]
        frames[i] = row
        row = old
        let prior = distances[i]
        distances[i] = distance
        distance = prior
      }
    }
    return frames
  }
}
