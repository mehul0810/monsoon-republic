import AegisCore
import simd

/// Screen-space bounds of the camera proxy, not visible pixels or a silhouette mask.
enum ProxyCoverage {
    struct Projection {
        let left: Float
        let top: Float
        let right: Float
        let bottom: Float
        let visibleRectangleFraction: Float
        let borderMarginFraction: Float
    }

    /// Unavailable when any corner crosses the near/far plane or has invalid clip coordinates.
    static func project(matrix: simd_float4x4, anchor: SIMD3<Float>, proxy: CameraVisibilityProxy,
                        width: Int, height: Int) -> Projection? {
        guard width > 0, height > 0 else { return nil }
        var left = Float.infinity, right = -Float.infinity
        var top = Float.infinity, bottom = -Float.infinity
        for x in [proxy.lower.x, proxy.upper.x] {
            for y in [proxy.lower.y, proxy.upper.y] {
                for z in [proxy.lower.z, proxy.upper.z] {
                    let point = anchor + SIMD3(x, y, z)
                    let clip = matrix * SIMD4(point, 1)
                    guard (0..<4).allSatisfy({ clip[$0].isFinite }), clip.w > 0.00001,
                          clip.z >= 0, clip.z <= clip.w else { return nil }
                    let px = (clip.x / clip.w + 1) * 0.5 * Float(width)
                    let py = (1 - clip.y / clip.w) * 0.5 * Float(height)
                    guard px.isFinite, py.isFinite else { return nil }
                    left = min(left, px); right = max(right, px)
                    top = min(top, py); bottom = max(bottom, py)
                }
            }
        }
        let w = Float(width), h = Float(height)
        let visibleWidth = max(0, min(w, right) - max(0, left))
        let visibleHeight = max(0, min(h, bottom) - max(0, top))
        return Projection(left: left, top: top, right: right, bottom: bottom,
                          visibleRectangleFraction: visibleWidth * visibleHeight / (w * h),
                          borderMarginFraction: min(left / w, (w - right) / w, top / h, (h - bottom) / h))
    }
}
