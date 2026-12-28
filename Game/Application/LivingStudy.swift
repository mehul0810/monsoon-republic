import AegisCore
import Foundation
import simd

enum LivingStudy {
  static let enabled = DistrictStudy.enabled && TeaStudy.enabled
    && ProcessInfo.processInfo.environment["MR_LIVING_DISTRICT"] == "1"
}

/// One fixed-step queue per direction. A car keeps its identity, travel and
/// wheel rotation until the session resets. Recycling occurs beyond the map.
struct AvenueLife {
  struct Car: Equatable {
    var position: SIMD2<Float>
    let direction: Float
    var speed: Float = 0
    var wheel: Float = 0
    var braking = false
    var progress: Float?
    var yaw: Float = 0
    var steering: Float = 0
    var heading: Float { progress != nil ? yaw : (direction > 0 ? .pi : 0) }
    var forward: SIMD2<Float> { [sin(heading),-cos(heading)] }
    var half: SIMD2<Float> { progress == nil ? [0.92,2.20] : CityCircuit.extent(forward) }
    func covers(_ point: SIMD2<Float>, radius: Float) -> Bool {
      let d = abs(position-point), h = half
      return d.x < h.x+radius && d.y < h.y+radius
    }
  }

  private(set) var cars = [
    Car(position:[3.46,-288],direction:1), Car(position:[3.46,-48],direction:1),
    Car(position:[-3.56,32],direction:-1), Car(position:[-3.56,235],direction:-1)
  ]
  private(set) var exposure = ExposureAdaptation(brightenStopsPerSecond:1.25, darkenStopsPerSecond:2.2)

  let isRegional: Bool
  var active: Bool { isRegional || LivingStudy.enabled }

  init(regional: Bool = false) {
    isRegional = regional
    if regional { cars = CityCircuit.commuters() }
  }

  func visible(_ car: Car, from point: SIMD2<Float>) -> Bool {
    simd_distance(car.position,point) < 115
  }

  func blocked(_ p: SIMD2<Float>, half: SIMD2<Float>) -> Bool {
    cars.contains { car in
      let d = abs(p-car.position)
      let limit = car.half+half
      return d.x < limit.x && d.y < limit.y
    }
  }

  mutating func step(_ dt: Float, scene: SceneSnapshot, walkers: [SIMD2<Float>],
                     rain: Float, dusk: Float, inside: Bool, sweep: Bounds? = nil) {
    guard dt.isFinite, dt > 0, dt <= 0.1, (0...1).contains(rain), (0...1).contains(dusk) else { return }
    if isRegional {
      CityCircuit.step(&cars,dt:dt,scene:scene,walkers:walkers,rain:rain,sweep:sweep)
      return
    }
    // Fixed-tick incident-light proxy. Render cadence and diagnostic
    // camera changes never feed back into the exposure or traffic.
    let key: Float = inside ? 0.154 : 0.205-0.042*rain-0.086*dusk
    exposure?.update(luminance:key,elapsedSeconds:dt)
    let previous = cars
    let f = abs(scene.car.forward)
    let half = f*2.18 + SIMD2(f.y,f.x)*0.90
    for i in previous.indices {
      var car = previous[i]
      var clearance: Float = 50
      func yieldTo(_ p: SIMD2<Float>, width: Float, extent: Float) {
        let distance = (p.y-car.position.y)*car.direction
        if abs(p.x-car.position.x)<width+1.04 && distance>=0 {
          clearance = min(clearance,distance-extent-2.20)
        }
      }
      yieldTo(scene.car.position,width:half.x,extent:half.y)
      if !scene.driving { yieldTo(scene.player.position,width:0.48,extent:0.48) }
      for p in walkers.prefix(32) { yieldTo(p,width:0.45,extent:0.45) }
      for j in previous.indices where j != i {
        yieldTo(previous[j].position,width:0.92,extent:2.20)
      }
      let cruise = (Float(6.4)+Float(i)*0.47)*(1-0.28*rain)
      let target = min(cruise,max(0,(clearance-1.6)*0.65))
      car.braking = target < car.speed-0.1 || target < 0.1
      car.speed += min(2*dt,max(-4*dt,target-car.speed))
      car.speed = min(car.speed,max(0,clearance-0.3)/dt)
      let travel = car.speed*dt
      car.position.y += travel*car.direction
      car.wheel = (car.wheel+travel/QuarterSession.tire).truncatingRemainder(dividingBy:2 * .pi)
      if car.position.y*car.direction > 380 {
        let entry = SIMD2(car.position.x,-380*car.direction)
        if simd_distance(scene.car.position,entry)>12, simd_distance(scene.player.position,entry)>12,
           // Opposing lanes have separate entrances. Two cars waiting
           // at opposite ends must not reserve each other's arrival.
           !previous.contains(where: { $0.direction == car.direction && simd_distance($0.position,entry)<12 }) {
          car.position = entry
        } else {
          car.position.y = 380*car.direction
          car.speed = 0
        }
      }
      cars[i] = car
    }
  }
}
