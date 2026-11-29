import AegisCore
import AegisMetal

enum MonsoonCamera {
    enum Failure: Error { case invalidPlayerProxy }

    /// World-axis bounds enclose the rotating torso, head and feet at every heading.
    static func continuity() throws -> StreetCameraContinuityOptions {
        // The rendered torso is 0.55 × 0.34 m: its maximum rotated half-extent is < 0.325 m.
        // Legs extend 0.26 m in x; the top of the head is 1.815 m and the feet reach ground level.
        guard let proxy = CameraVisibilityProxy(lower: [-0.325, 0, -0.325], upper: [0.325, 1.815, 0.325])
        else { throw Failure.invalidPlayerProxy }
        return StreetCameraContinuityOptions(proxy: proxy, anticipation: 6.5, speed: 6)
    }
}
