import simd

extension QuarterStreetscape {
  /// Built-in joinery remains inside the wardrobe's collision footprint.
  /// The moving front panel is a separate fitting driven by the E action.
  mutating func bungalowWardrobe() {
    // The doors face the bed from a shallow room divider.
    func position(_ point: V3) -> V3 { [point.x - 1.8, point.y, 10.8 - point.z] }
    func wardrobeBox(_ center: V3, _ size: V3, _ finish: Finish, _ color: V3) {
      box(position(center), size, finish, color)
    }
    func wardrobeQuad(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ finish: Finish, _ color: V3) {
      quad(position(d), position(c), position(b), position(a), finish, color)
    }
    let oak: V3 = [0.37,0.22,0.11]
    let inside: V3 = [0.30,0.19,0.11]
    let shadow: V3 = [0.12,0.09,0.065]
    let metal: V3 = [0.22,0.21,0.18]

    // A fixed full-height cabinet fills the space to the window-side wall.
    box([42.11,1.49,3.45],[1.78,2.82,0.70],.wood,oak)
    for x: Float in [41.67,42.55] {
      box([x,1.49,3.806],[0.86,2.68,0.014],.wood,oak * 1.08)
      box([x + 0.29,1.17,3.819],[0.023,0.34,0.012],.metal,metal)
    }

    // Recessed back, end panels and continuous ceiling-height frame.
    wardrobeBox([46.3,1.49,7.68],[2.96,2.82,0.035],.wood,inside)
    for x: Float in [44.84,47.76] {
      wardrobeBox([x,1.49,7.35],[0.08,2.82,0.70],.wood,oak)
    }
    wardrobeBox([46.3,0.12,7.35],[3.0,0.16,0.70],.wood,shadow)
    wardrobeBox([46.3,2.88,7.35],[3.0,0.10,0.70],.wood,oak)
    wardrobeBox([46.3,2.49,7.35],[2.85,0.045,0.62],.wood,oak)
    // The top shelf and dark inset give the open bay depth.
    wardrobeBox([46.3,0.94,7.35],[2.85,0.055,0.62],.wood,oak)
    wardrobeBox([46.3,2.15,7.23],[2.78,0.026,0.026],.metal,[0.52,0.47,0.37])

    // Three long drawer fronts per bay with narrow shadow gaps and inset pulls.
    for x: Float in [45.58,47.02] {
      for y: Float in [0.295,0.525,0.755] {
        wardrobeBox([x,y,7.095],[1.39,0.216,0.045],.wood,oak)
        wardrobeBox([x,y+0.068,7.070],[0.34,0.012,0.008],.metal,metal)
      }
    }

    // Separate metal tracks define the sliding panel's full range of travel.
    for y: Float in [0.17,2.81] {
      wardrobeBox([46.3,y,7.02],[2.86,0.025,0.035],.metal,metal)
    }

    // Slender hangers sit on the rail above the simulated garment meshes.
    for x: Float in [45.16,45.43,45.73,46.30,46.86,47.38] {
      wardrobeBox([x,2.08,7.18],[0.012,0.14,0.012],.metal,metal)
      let peak: V3 = [x,2.015,7.17]
      for side: Float in [-1,1] {
        let end: V3 = [x+side*0.18,1.93,7.17]
        let thickness: V3 = [0,0.012,0]
        wardrobeQuad(peak-thickness,end-thickness,end+thickness,peak+thickness,.wood,oak)
      }
    }
  }
}
